# build - compilations run by l2s, for build scripts (build.sl)
#
#   import build.sl
#
#   compilation-new
#   "src/app.sl" compilation-add-file
#   "build/app" compilation-output
#   2 compilation-opt
#   "-W all" compilation-flags
#   dup compilation-run 0 != if dup compilation-print end
#   dup compilation-artifact-path puts cr       # build/app
#   compilation-free
#
#   dyn_arr of compilations  build-jobs compilation-run-all   # the number that failed
#
# A compilation holds what one run of the compiler builds: its source files
# and options.  compilation-run runs the compiler (l2s: $L2S, else the one
# in the PATH; compilation-compiler names another) in a child process and
# keeps what it reported: the exit status, the artifact's path, the
# diagnostics as records (Diagnostic, read from --diagnostics-format
# json), the counts of errors and warnings, the other lines it wrote, and
# the times (the run's wall time and the compile's own, from
# --time-report-format json).  compilation-run-all runs a list of them,
# up to N at once, each in its own process, and prints what each
# reported in the order of the list, a compilation's once those before it
# are done: the output is the same however the runs overlap.  With no -j N
# on the script's command line build-jobs is 0: as many at once as there
# are CPUs and as the free memory allows.  Ctrl-C (or SIGTERM) ends the
# compilers and all they started, then the script.
#
# The options (each word takes the compilation and gives it back; strings
# are copied):
#   compilation-add-file     a source file
#   compilation-add-source   source text
#   compilation-output       -o PATH
#   compilation-artifact     --artifact KIND (exe, shared, static, obj,
#                            module)
#   compilation-opt          -O LEVEL (0 to 3; -1, the default, gives none)
#   compilation-debug        --debug when the flag is set
#   compilation-include      -I DIR          (each call adds one)
#   compilation-define       -D NAME
#   compilation-lib          -l LIB
#   compilation-link-option  an argument for the linker as l2s takes it
#                            ("-L/opt/lib", "-Wl,-rpath,/opt/lib")
#   compilation-flags        any other options, as text split at spaces
#   compilation-argument     one argument of the command line, as it is
#   compilation-metaprogram  --metaprogram FILE
#   compilation-plugin       -p NAME
#   compilation-compiler     the compiler to run
#   compilation-cwd          the directory it runs in (the program's when
#                            not given)
#   compilation-expect       the message of a diagnostic to leave out of the
#                            results
# compilation-exec runs it on the program's terminal instead, reading
# nothing of what it reports: what a metaprogram (`l2s --metaprogram FILE`,
# stdlib/meta/default.sl) does with the arguments it was given.
#
# A compilation of one file compiles that file; of more, a file importing
# each one, by its absolute path.  That file, source text and the time
# report are files in memory (memfd_create), which the compiler opens as
# /proc/PID/fd/N, PID the script's: nothing is left of them however the
# script ends.
#
# The results, valid until the next run or compilation-free:
#   compilation-status         the exit status (-1 before a run)
#   compilation-ok?            the status is 0
#   compilation-artifact-path  what the compiler built ("" when nothing,
#                              as for --check)
#   compilation-diagnostic-count, compilation-diagnostic
#   compilation-errors, compilation-warnings
#   compilation-log            the compiler's other output
#   compilation-ms             the run's wall time in milliseconds
#   compilation-compile-us     the compile's own time (the report's total)
#   compilation-time-report    the time report, JSON text (json_parse it
#                              for the phases)
# A Diagnostic has a severity ("error", "warning", ...), a code
# ("parser-nested-definition"), a message, a path, a line, a column, a
# length and lists of notes and helps (diagnostic-severity, ...).
#
# A build script is a program: `l2 build` compiles and runs the build.sl
# of a directory, with the arguments after --, as does `l2s --build`.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import time.sl
import json.sl
import errno.sl

struct Diagnostic
    field severity ptr
    field severity_len i64
    field code ptr
    field code_len i64
    field message ptr
    field message_len i64
    field path ptr
    field path_len i64
    field line i64
    field column i64
    field length i64
    field notes ptr
    field helps ptr
end

struct Compilation
    field compiler ptr
    field compiler_len i64
    field output ptr
    field output_len i64
    field artifact ptr
    field artifact_len i64
    field metaprogram ptr
    field metaprogram_len i64
    field cwd ptr
    field cwd_len i64
    field opt i64
    field debug i64
    field files ptr
    field includes ptr
    field defines ptr
    field libs ptr
    field link ptr
    field flags ptr
    field plugins ptr
    field texts ptr         # the source texts; each is an empty name in files
    field mems ptr          # the run's files in memory (Fd each)
    field expected ptr
    field failure ptr
    field failure_len i64
    field pid i64
    field started i64
    field outfd Fd
    field errfd Fd
    field driver ptr
    field driver_len i64
    field reportfd Fd       # the time report's file in memory (0: none), its path
    field report ptr
    field report_len i64
    field status i64
    field ms i64
    field compile_us i64
    field result ptr
    field result_len i64
    field diags ptr
    field errors i64
    field warnings i64
    field log ptr
    field timing ptr
    field timing_len i64
end

# ---------------------------------------------------------------------------
#  Strings and string lists the records own
# ---------------------------------------------------------------------------

#__build_put [*, cell:ptr, addr:ptr | len:int] -> [*]
# Stores a copy of the string at the two cells from cell (address, then
# length).
word __build_put
    str_copy
    let cell a n in
        cell a !
        cell 8 + n !
    end
end

#__build_drop_str [* | cell:ptr] -> [*]
# Frees the string held at the two cells from cell, and clears them.
word __build_drop_str
    let cell in
        cell @ if cell @ cell 8 + @ str_free end
        cell 0 !
        cell 8 + 0 !
    end
end

#__build_get [* | cell:ptr] -> [*, addr:ptr | len:int]
# The string held at the two cells from cell ("" when none).
word __build_get
    dup @ if dup @ swap 8 + @ else drop "" end
end

#__build_set [*, c:ptr, offset:int, addr:ptr | len:int] -> [* | c:ptr]
# Sets the string field at the offset to a copy of the string.
word __build_set
    let c off a n in
        c off + __build_drop_str
        c off + a n __build_put
        c
    end
end

#__build_add [*, c:ptr, offset:int, addr:ptr | len:int] -> [* | c:ptr]
# Adds a copy of the string to the string list at the offset.
word __build_add
    let c off a n in
        c off + @ a n str_copy strlist_push
        c off + swap !
        c
    end
end

#__build_sl_free [* | sl:ptr] -> [*]
# Frees a string list and its strings.
word __build_sl_free
    let sl in
        sl strlist_len for i in sl i strlist_get str_free end
        sl strlist_free
    end
end

#__build_sl_copy [* | sl:ptr] -> [* | copy:ptr]
# A string list of copies of the list's strings.
word __build_sl_copy
    let sl in
        strlist_new
        sl strlist_len for i in sl i strlist_get str_copy strlist_push end
    end
end

# ---------------------------------------------------------------------------
#  Diagnostics
# ---------------------------------------------------------------------------

#__build_json_strs [* | node:ptr] -> [* | sl:ptr]
# The strings of a JSON array, as a string list of copies.
word __build_json_strs
    let j in
        strlist_new
        j json_len for i in j i json_at json_str str_copy strlist_push end
    end
end

#__build_diag [* | node:ptr] -> [* | d:ptr]
# A diagnostic record from l2s's JSON object.
word __build_diag
    let j in
        Diagnostic.size halloc
        dup Diagnostic.size memzero
        let d in
            d Diagnostic.severity.offset + j "severity" json_get json_str __build_put
            d Diagnostic.code.offset + j "code" json_get json_str __build_put
            d Diagnostic.message.offset + j "message" json_get json_str __build_put
            d Diagnostic.path.offset + j "path" json_get json_str __build_put
            d j "line" json_get json_int Diagnostic.line!
            d j "column" json_get json_int Diagnostic.column!
            d j "length" json_get json_int Diagnostic.length!
            d j "notes" json_get __build_json_strs Diagnostic.notes!
            d j "helps" json_get __build_json_strs Diagnostic.helps!
            d
        end
    end
end

#diagnostic-free [* | d:ptr] -> [*]
# Frees a diagnostic record (compilation-free frees a compilation's).
word diagnostic-free
    let d in
        d Diagnostic.severity.offset + __build_drop_str
        d Diagnostic.code.offset + __build_drop_str
        d Diagnostic.message.offset + __build_drop_str
        d Diagnostic.path.offset + __build_drop_str
        d Diagnostic.notes@ __build_sl_free
        d Diagnostic.helps@ __build_sl_free
        d hfree
    end
end

#diagnostic-severity [* | d:ptr] -> [*, addr:ptr | len:int]
# "error", "warning", "note", ...
word diagnostic-severity Diagnostic.severity.offset + __build_get end

#diagnostic-code [* | d:ptr] -> [*, addr:ptr | len:int]
# The diagnostic's code ("parser-nested-definition"; l2s --explain CODE).
word diagnostic-code Diagnostic.code.offset + __build_get end

#diagnostic-message [* | d:ptr] -> [*, addr:ptr | len:int]
word diagnostic-message Diagnostic.message.offset + __build_get end

#diagnostic-path [* | d:ptr] -> [*, addr:ptr | len:int]
# The file it is about ("" when none).
word diagnostic-path Diagnostic.path.offset + __build_get end

#diagnostic-line [* | d:ptr] -> [* | n:int]
# Its line, from 1 (0 when it has no place).
word diagnostic-line Diagnostic.line@ end

#diagnostic-column [* | d:ptr] -> [* | n:int]
# Its column, from 1.
word diagnostic-column Diagnostic.column@ end

#diagnostic-length [* | d:ptr] -> [* | n:int]
# The length of the text it marks.
word diagnostic-length Diagnostic.length@ end

#diagnostic-notes [* | d:ptr] -> [* | sl:ptr]
# Its notes, a string list (the record's own).
word diagnostic-notes Diagnostic.notes@ end

#diagnostic-helps [* | d:ptr] -> [* | sl:ptr]
# Its helps, a string list (the record's own).
word diagnostic-helps Diagnostic.helps@ end

#diagnostic-error? [* | d:ptr] -> [* | flag:flag]
word diagnostic-error? diagnostic-severity "error" streq end

#__build_lines_to [*, sb:ptr, sl:ptr, prefix_addr:ptr | prefix_len:int] -> [* | sb:ptr]
# Each string of the list as a line of the buffer, after the prefix.
word __build_lines_to
    let sb sl p pn in
        sl strlist_len for i in
            sb p pn strbuf_append sl i strlist_get strbuf_append 10 strbuf_append_char sb!
        end
        sb
    end
end

#diagnostic-text [* | d:ptr] -> [*, own addr:ptr | len:int]
# The diagnostic as text, as l2s writes it without the source lines (a
# new string, ending in a newline):
#   error[CODE]: MESSAGE
#     --> PATH:LINE:COLUMN
#     = note: NOTE
#     = help: HELP
word diagnostic-text
    let d in
        256 strbuf_new
        d diagnostic-severity strbuf_append
        d diagnostic-code nip if "[" strbuf_append d diagnostic-code strbuf_append "]" strbuf_append end
        ": " strbuf_append d diagnostic-message strbuf_append 10 strbuf_append_char
        d diagnostic-path nip if
            "  --> " strbuf_append d diagnostic-path strbuf_append
            d diagnostic-line if
                ":" strbuf_append d diagnostic-line strbuf_append_int
                ":" strbuf_append d diagnostic-column strbuf_append_int
            end
            10 strbuf_append_char
        end
        d diagnostic-notes "  = note: " __build_lines_to
        d diagnostic-helps "  = help: " __build_lines_to
        strbuf_detach
    end
end

#diagnostic-print [* | d:ptr] -> [*]
# Writes diagnostic-text to stderr.
word diagnostic-print diagnostic-text 2dup ewrite_buf str_free end

# ---------------------------------------------------------------------------
#  Compilations and their options
# ---------------------------------------------------------------------------

#compilation-new [*] -> [* | own c:ptr]
# A compilation of nothing yet, with no options.
word compilation-new
    Compilation.size halloc
    dup Compilation.size memzero
    dup -1 Compilation.opt!
    dup -1 Compilation.status!
    dup strlist_new Compilation.files!
    dup strlist_new Compilation.includes!
    dup strlist_new Compilation.defines!
    dup strlist_new Compilation.libs!
    dup strlist_new Compilation.link!
    dup strlist_new Compilation.flags!
    dup strlist_new Compilation.plugins!
    dup strlist_new Compilation.texts!
    dup 4 da_new Compilation.mems!
    dup strlist_new Compilation.expected!
    dup 16 da_new Compilation.diags!
end

#compilation-add-file [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# Adds a source file.
word compilation-add-file Compilation.files.offset -rot __build_add end

#compilation-output [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# The output path (-o).
word compilation-output Compilation.output.offset -rot __build_set end

#compilation-artifact [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# The kind of artifact (--artifact): exe, shared, static, obj or module.
word compilation-artifact Compilation.artifact.offset -rot __build_set end

#compilation-metaprogram [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# The metaprogram the compiler runs (--metaprogram FILE).
word compilation-metaprogram Compilation.metaprogram.offset -rot __build_set end

#compilation-compiler [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# The compiler to run (a path, or a name looked up in the PATH).
word compilation-compiler Compilation.compiler.offset -rot __build_set end

#compilation-cwd [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# The directory the compiler runs in (its relative paths are from there).
word compilation-cwd Compilation.cwd.offset -rot __build_set end

#compilation-opt [*, c:ptr | level:int] -> [* | c:ptr]
# The optimization level, -O0 to -O3 (-1: the compiler's default).
word compilation-opt over swap Compilation.opt! end

#compilation-debug [*, c:ptr | flag:flag] -> [* | c:ptr]
# Compiles with --debug when the flag is set.
word compilation-debug over swap Compilation.debug! end

#compilation-include [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# Adds an import directory (-I).
word compilation-include Compilation.includes.offset -rot __build_add end

#compilation-define [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# Defines a name for ifdef (-D).
word compilation-define Compilation.defines.offset -rot __build_add end

#compilation-lib [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# Links a library (-l LIB: "m", "libfoo.so" or a path).
word compilation-lib Compilation.libs.offset -rot __build_add end

#compilation-link-option [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# Adds an argument for the linker, as l2s takes it ("-L/opt/lib",
# "-Wl,-rpath,/opt/lib", a FILE.o).
word compilation-link-option Compilation.link.offset -rot __build_add end

#compilation-plugin [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# Adds a plugin (-p NAME).
word compilation-plugin Compilation.plugins.offset -rot __build_add end

#compilation-flags [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# Adds options given as text, split at spaces ("-W all --strip").
word compilation-flags
    split_ws
    let c sl in
        sl strlist_len for i in
            c Compilation.flags.offset sl i strlist_get __build_add drop
        end
        sl strlist_free
        c
    end
end

#compilation-argument [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# Adds one argument to the compiler's command line as it is, spaces and
# all: an option, its value, a file, `--` and what is after it.
word compilation-argument Compilation.flags.offset -rot __build_add end

#compilation-expect [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# A message that is no news: a diagnostic with exactly this message, but
# an error, is left out of the results (not counted, not printed).
word compilation-expect Compilation.expected.offset -rot __build_add end

#__build_fail [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# Records a failure found before a run (the first one is kept).
word __build_fail
    let c a n in
        c Compilation.failure@ 0 == if c Compilation.failure.offset a n __build_set drop end
        c
    end
end

#compilation-add-source [*, c:ptr, addr:ptr | len:int] -> [* | c:ptr]
# Adds source text (copied).
word compilation-add-source
    Compilation.texts.offset -rot __build_add
    Compilation.files.offset "" __build_add
end

#compilation-name [* | c:ptr] -> [*, addr:ptr | len:int]
# What the compilation is called in messages: its output, else its first
# file.
word compilation-name
    let c in
        c Compilation.output@ if c Compilation.output.offset + __build_get ret end
        c Compilation.files@ strlist_len if
            c Compilation.files@ 0 strlist_get dup if ret end
            2drop "source text" ret
        end
        "compilation"
    end
end

# ---------------------------------------------------------------------------
#  Results
# ---------------------------------------------------------------------------

#compilation-status [* | c:ptr] -> [* | code:int]
# The compiler's exit status: 0 when it succeeded, -1 before a run.
word compilation-status Compilation.status@ end

#compilation-ok? [* | c:ptr] -> [* | flag:flag]
word compilation-ok? Compilation.status@ 0 == end

#compilation-artifact-path [* | c:ptr] -> [*, addr:ptr | len:int]
# The path of what the compiler built ("" when it built nothing).
word compilation-artifact-path Compilation.result.offset + __build_get end

#compilation-diagnostic-count [* | c:ptr] -> [* | n:int]
word compilation-diagnostic-count Compilation.diags@ da_len end

#compilation-diagnostic [*, c:ptr | i:int] -> [* | d:ptr]
# Diagnostic i, from 0, in the order the compiler reported them.
word compilation-diagnostic swap Compilation.diags@ swap da_get end

#compilation-errors [* | c:ptr] -> [* | n:int]
# The number of diagnostics that are errors.
word compilation-errors Compilation.errors@ end

#compilation-warnings [* | c:ptr] -> [* | n:int]
# The number of diagnostics that are warnings.
word compilation-warnings Compilation.warnings@ end

#compilation-log [* | c:ptr] -> [*, addr:ptr | len:int]
# What else the compiler wrote, stdout's lines then stderr's (a program
# --run ran included), but the diagnostics and the line naming the
# artifact.
word compilation-log
    Compilation.log@ dup if strbuf_str else drop "" end
end

#compilation-ms [* | c:ptr] -> [* | ms:int]
# The run's wall time in milliseconds.
word compilation-ms Compilation.ms@ end

#compilation-compile-us [* | c:ptr] -> [* | us:int]
# The compile's own time in microseconds, from its time report (0 when it
# wrote none).
word compilation-compile-us Compilation.compile_us@ end

#compilation-time-report [* | c:ptr] -> [*, addr:ptr | len:int]
# The compiler's time report, JSON text ("" when it wrote none).
word compilation-time-report Compilation.timing.offset + __build_get end

#compilation-print [* | c:ptr] -> [*]
# Writes the compilation's diagnostics, its other output and, when it
# failed, a line saying so, to stderr.
word compilation-print
    let c in
        c compilation-diagnostic-count for i in c i compilation-diagnostic diagnostic-print end
        c compilation-log ewrite_buf
        c compilation-status 0 != if
            64 strbuf_new "build: " strbuf_append c compilation-name strbuf_append
            " failed (status " strbuf_append c compilation-status strbuf_append_int ")\n" strbuf_append
            dup strbuf_str ewrite_buf strbuf_free
        end
    end
end

#__build_reset [* | c:ptr] -> [* | c:ptr]
# Forgets the results of the last run.
word __build_reset
    let c in
        c Compilation.diags@ da_len for i in c Compilation.diags@ i da_get diagnostic-free end
        c Compilation.diags@ da_clear drop
        c Compilation.result.offset + __build_drop_str
        c Compilation.timing.offset + __build_drop_str
        c Compilation.log@ dup if strbuf_free else drop end
        c 0 Compilation.log!
        c -1 Compilation.status!
        c 0 Compilation.errors!
        c 0 Compilation.warnings!
        c 0 Compilation.ms!
        c 0 Compilation.compile_us!
        c
    end
end

#compilation-free [* | c:ptr] -> [*]
# Frees the compilation, its results and its strings, and removes the
# temporary files of its source text.
word compilation-free
    __build_reset
    let c in
        c Compilation.files@ __build_sl_free
        c Compilation.includes@ __build_sl_free
        c Compilation.defines@ __build_sl_free
        c Compilation.libs@ __build_sl_free
        c Compilation.link@ __build_sl_free
        c Compilation.flags@ __build_sl_free
        c Compilation.plugins@ __build_sl_free
        c Compilation.texts@ __build_sl_free
        c Compilation.mems@ da_free
        c Compilation.expected@ __build_sl_free
        c Compilation.diags@ da_free
        c Compilation.compiler.offset + __build_drop_str
        c Compilation.output.offset + __build_drop_str
        c Compilation.artifact.offset + __build_drop_str
        c Compilation.metaprogram.offset + __build_drop_str
        c Compilation.cwd.offset + __build_drop_str
        c Compilation.failure.offset + __build_drop_str
        c hfree
    end
end

# ---------------------------------------------------------------------------
#  Running the compiler
# ---------------------------------------------------------------------------

#__build_default_compiler [*] -> [*, addr:ptr | len:int]
# $L2S when set, else the l2s the PATH has (a new string).
word __build_default_compiler
    "L2S" getenv over 0 > and if str_copy ret end
    2drop "l2s" which if ret end
    2drop "l2s" str_copy
end

#__build_opt_flag [* | level:int] -> [*, addr:ptr | len:int]
# -O0 to -O3.
word __build_opt_flag
    dup 0 <= if drop "-O0" ret end
    dup 1 == if drop "-O1" ret end
    2 == if "-O2" else "-O3" end
end

#__build_opts [*, sl:ptr, list:ptr, opt_addr:ptr | opt_len:int] -> [* | sl:ptr]
# Each string of the list added to the command line, after the option
# when it is not "".
word __build_opts
    let sl list oa on in
        list strlist_len for i in
            on if sl oa on strlist_push sl! end
            sl list i strlist_get strlist_push sl!
        end
        sl
    end
end

#__build_str_opt [*, sl:ptr, c:ptr, offset:int, opt_addr:ptr | opt_len:int] -> [* | sl:ptr]
# The option and the string field at the offset added to the command line,
# when the field is set.
word __build_str_opt
    let sl c off oa on in
        c off + @ if sl oa on strlist_push c off + __build_get strlist_push sl! end
        sl
    end
end

#__build_source [* | c:ptr] -> [*, addr:ptr | len:int]
# The file to compile: the only one, else the driver importing each one.
word __build_source
    dup Compilation.driver@ if Compilation.driver.offset + __build_get ret end
    Compilation.files@ 0 strlist_get
end

#__build_argv [*, c:ptr | told:flag] -> [* | sl:ptr]
# The compiler's command line (its strings the compilation's own), with
# the options that make it report as compilation-run reads it when told.
word __build_argv
    let c told in
        strlist_new
        c Compilation.compiler.offset + __build_get strlist_push
        told if "--diagnostics-format" strlist_push "json" strlist_push end
        told c Compilation.report@ 0 != and if
            "--time-report" strlist_push c Compilation.report.offset + __build_get strlist_push
            "--time-report-format" strlist_push "json" strlist_push
        end
        c Compilation.output.offset "-o" __build_str_opt
        c Compilation.artifact.offset "--artifact" __build_str_opt
        c Compilation.opt@ 0 >= if c Compilation.opt@ __build_opt_flag strlist_push end
        c Compilation.debug@ if "--debug" strlist_push end
        c Compilation.includes@ "-I" __build_opts
        c Compilation.defines@ "-D" __build_opts
        c Compilation.libs@ "-l" __build_opts
        c Compilation.link@ "" __build_opts
        c Compilation.metaprogram.offset "--metaprogram" __build_str_opt
        c Compilation.plugins@ "-p" __build_opts
        c Compilation.files@ strlist_len 0 > if c __build_source strlist_push end
        c Compilation.flags@ "" __build_opts
    end
end

#__build_command [* | sl:ptr] -> [* | cmd:ptr]
# A command of the list's strings (the program first).
word __build_command
    let sl in
        sl 0 strlist_get cmd_new
        sl strlist_len 1 - for i in sl i 1 + strlist_get cmd_arg end
    end
end

#__build_abs [*, c:ptr, addr:ptr | len:int] -> [*, addr:ptr | len:int]
# The path made absolute from the compilation's directory (a new string).
word __build_abs
    let c a n in
        a n is_absolute? not c Compilation.cwd@ 0 != and if
            c Compilation.cwd.offset + __build_get a n path_join
            2dup path_abs 2swap str_free
        else
            a n path_abs
        end
    end
end

#__build_memfd [*] -> [* | fd:Fd]
# An anonymous file for a child's output, or a negative errno.
word __build_memfd "l2-build" drop 1 syscall.memfd_create end

#__build_fd_path [* | fd:Fd] -> [*, addr:ptr | len:int]
# The path the compiler opens the script's descriptor by (a new string).
word __build_fd_path
    let fd in
        32 strbuf_new "/proc/" strbuf_append syscall.getpid int>str strbuf_append
        "/fd/" strbuf_append fd int>str strbuf_append strbuf_detach
    end
end

#__build_mem_file [*, c:ptr, addr:ptr | len:int] -> [*, path:ptr, path_len:int | ok:flag]
# A file in memory with the text, for this run: its path (a new string);
# ok is 0 when it cannot be made (a failure recorded).
word __build_mem_file
    __build_memfd
    let c a n fd in
        fd 0 >= if
            c c Compilation.mems@ fd da_push Compilation.mems!
            fd a n write_all n == if fd __build_fd_path 1 ret end
        end
        c "cannot make a file in memory" __build_fail drop
        "" str_copy 0
    end
end

#__build_mems_close [* | c:ptr] -> [*]
# The run's files in memory go.
word __build_mems_close
    Compilation.mems@ let m in
        m da_len for i in m i da_get close ignore end
        m da_clear drop
    end
end

#__build_driver [* | c:ptr] -> [* | ok:flag]
# The compilation's driver: for source text its file, for more than one
# file a file importing each one; 0 when it cannot be written (a failure
# recorded).
word __build_driver
    256 strbuf_new 0
    let c sb text in
        defer sb strbuf_free end
        c Compilation.files@ strlist_len let files in
            files for i in
                c Compilation.files@ i strlist_get let fa fn in
                    fn if
                        files 1 == if 1 ret end
                        c fa fn __build_abs
                    else
                        c c Compilation.texts@ text strlist_get __build_mem_file
                        text 1 + text!
                        not if str_free 0 ret end
                    end
                end
                let pa pn in
                    defer pa pn str_free end
                    files 1 == if c Compilation.driver.offset + pa pn __build_put 1 ret end
                    sb "import " strbuf_append pa pn strbuf_append 10 strbuf_append_char sb!
                end
            end
        end
        c sb strbuf_str __build_mem_file
        let pa pn ok in
            ok if c Compilation.driver.offset + pa pn __build_put end
            pa pn str_free
            ok
        end
    end
end

#__build_slurp [* | fd:Fd] -> [*, addr:ptr | len:int]
# The contents of the descriptor's file from its start (a new string); the
# descriptor is closed.
word __build_slurp
    let fd in
        fd 0 0 syscall.lseek drop
        fd fd_read_all ignore
        fd close ignore
    end
end

#__build_log [*, c:ptr, addr:ptr | len:int] -> [*]
# Adds a line to the compilation's log.
word __build_log
    let c a n in
        c Compilation.log@ 0 == if c 256 strbuf_new Compilation.log! end
        c Compilation.log@ a n strbuf_append 10 strbuf_append_char
        c swap Compilation.log!
    end
end

#__build_take_out [*, c:ptr, addr:ptr | len:int] -> [*]
# The compiler's stdout: "[info] built PATH" (or "[info] PATH is up to
# date") names the artifact; the other lines go to the log.
word __build_take_out
    lines
    let c sl in
        sl strlist_len for i in
            sl i strlist_get
            let la ln in
                la ln "[info] built " starts_with? if
                    c la 13 + ln 13 - trim __build_abs
                    let pa pn in c Compilation.result.offset + __build_drop_str
                        c Compilation.result.offset + pa pn __build_put pa pn str_free end
                elif la ln "[info] " starts_with? la ln " is up to date" ends_with? and if
                    c la 7 + ln 21 - trim __build_abs
                    let pa pn in c Compilation.result.offset + __build_drop_str
                        c Compilation.result.offset + pa pn __build_put pa pn str_free end
                else
                    c la ln __build_log
                end
            end
        end
        sl strlist_free
    end
end

#__build_keep_diag [*, c:ptr | d:ptr] -> [*]
# Adds the diagnostic to the results, or frees it when it is an expected
# one (compilation-expect).
word __build_keep_diag
    let c d in
        d diagnostic-error? not if
            c Compilation.expected@ d diagnostic-message strlist_has? if d diagnostic-free ret end
        end
        c Compilation.diags@ d da_push c swap Compilation.diags!
        d diagnostic-error? if c dup Compilation.errors@ 1 + Compilation.errors! end
        d diagnostic-severity "warning" streq if c dup Compilation.warnings@ 1 + Compilation.warnings! end
    end
end

#__build_take_err [*, c:ptr, addr:ptr | len:int] -> [*]
# The compiler's stderr: each JSON line is a diagnostic; the other lines go
# to the log.
word __build_take_err
    lines
    let c sl in
        sl strlist_len for i in
            sl i strlist_get
            let la ln in
                la ln "{" starts_with? if la ln json_parse else 0 end
                let j in
                    j if
                        j __build_diag
                        c swap __build_keep_diag
                        j json_free
                    else
                        c la ln __build_log
                    end
                end
            end
        end
        sl strlist_free
    end
end

#__build_ms_us [*, addr:ptr | len:int] -> [* | us:int]
# Milliseconds written in decimal ("49.777") as microseconds.
word __build_ms_us
    0 0 0
    let a n v frac point in
        n for i in
            a i + c@
            let ch in
                ch '.' == if
                    1 point!
                elif ch '0' >= ch '9' <= and if
                    point not frac 3 < or if v 10 * ch '0' - + v! end
                    point if frac 1 + frac! end
                end
            end
        end
        while frac 3 < do v 10 * v! frac 1 + frac! end
        v
    end
end

#__build_take_report [* | c:ptr] -> [*]
# Reads the time report: its text and its total.
word __build_take_report
    let c in
        c Compilation.report@ 0 == if ret end
        c Compilation.report.offset + __build_drop_str
        c Compilation.reportfd@ __build_slurp
        let ta tn in
            c 0 Compilation.reportfd!
            tn if
                c Compilation.timing.offset + ta tn __build_put
                ta tn json_parse
                let j in
                    j if
                        j "total_ms" json_get
                        dup json_type JSON_INT == if json_int 1000 * else json_str __build_ms_us end
                        c swap Compilation.compile_us!
                        j json_free
                    end
                end
            end
            ta tn str_free
        end
    end
end

#__build_finish [*, c:ptr | code:int] -> [*]
# Takes what the run left: the status, the output, the time report; its
# files in memory go.
word __build_finish
    let c code in
        c code Compilation.status!
        c 0 Compilation.pid!
        c Compilation.started@ if c c Compilation.started@ elapsed_ms Compilation.ms! end
        c Compilation.outfd@ 0 > if
            c Compilation.outfd@ __build_slurp let oa on in c oa on __build_take_out oa on str_free end
        end
        c Compilation.errfd@ 0 > if
            c Compilation.errfd@ __build_slurp let ea en in c ea en __build_take_err ea en str_free end
        end
        c 0 Compilation.outfd!
        c 0 Compilation.errfd!
        c __build_take_report
        c Compilation.failure@ if c c Compilation.failure.offset + __build_get __build_log end
        c Compilation.driver.offset + __build_drop_str
        c __build_mems_close
    end
end

#__build_ready [* | c:ptr] -> [* | ok:flag]
# The compiler named and the file of the sources written; 0 when that
# failed, the compilation finished with a status of 2.
word __build_ready
    let c in
        c Compilation.failure@ if c 2 __build_finish 0 ret end
        c Compilation.compiler@ 0 == if
            __build_default_compiler
            let a n in c Compilation.compiler.offset a n __build_set drop a n str_free end
        end
        c __build_driver if 1 ret end
        c 2 __build_finish 0
    end
end

#__build_run_command [*, c:ptr, told:flag, in_fd:Fd, out_fd:Fd | err_fd:Fd] -> [* | pid:int]
# Starts the compiler in the compilation's directory (-1: the program's own
# stdin, stdout, stderr).  It ends when the script does; with an in_fd of
# its own it is a process group too (the terminal's Ctrl-C does not reach
# it, and it could not read the terminal).
word __build_run_command
    let c told i o e in
        c told __build_argv
        let sl in
            sl __build_command
            c Compilation.cwd@ if c Compilation.cwd.offset + __build_get cmd_cwd end
            let cmd in
                cmd cmd_tied i 0 >= if cmd_group end drop
                cmd i o e cmd_spawn_fds
                cmd cmd_free
            end
            sl strlist_free
        end
    end
end

#__build_start [*, c:ptr | in_fd:Fd] -> [* | started:flag]
# Starts the compiler on the compilation (in_fd: see __build_run_command): 1, its pid in the record; else
# 0, the compilation finished with a status of 2 (nothing to compile, a
# file that could not be written) or the negative errno of the start.
word __build_start
    swap __build_reset swap
    let c i in
        c Compilation.files@ strlist_len 0 == if c "no source file" __build_fail drop end
        c __build_ready not if 0 ret end
        __build_memfd let fd in
            fd 0 >= if
                c fd Compilation.reportfd!
                fd __build_fd_path let pa pn in c Compilation.report.offset + pa pn __build_put pa pn str_free end
            end
        end
        c __build_memfd Compilation.outfd!
        c __build_memfd Compilation.errfd!
        c monotonic_ns Compilation.started!
        c 1 i c Compilation.outfd@ c Compilation.errfd@ __build_run_command
        let pid in
            pid 0 < if c pid __build_finish 0 ret end
            c pid Compilation.pid!
            1
        end
    end
end

#compilation-run [* | c:ptr] -> [* | code:int]
# Runs the compiler on the compilation and waits for it: its exit status
# (also compilation-status), with the results kept in the compilation.
# Nothing is printed (compilation-print does).
word compilation-run
    let c in
        c -1 __build_start if c c Compilation.pid@ wait_code __build_finish end
        c compilation-status
    end
end

#compilation-exec [* | c:ptr] -> [* | code:int]
# Runs the compiler on the compilation with the program's own stdin, stdout
# and stderr, and waits for it: its exit status, as its command line would
# give it.  The compiler reads the source files from its options when the
# compilation has none; of the results, only compilation-status and
# compilation-ms are kept.
word compilation-exec
    __build_reset
    let c in
        c __build_ready not if c compilation-log ewrite_buf c compilation-status ret end
        c monotonic_ns Compilation.started!
        c 0 -1 -1 -1 __build_run_command dup 0 >= if wait_code end
        c swap __build_finish
        c compilation-status
    end
end

#build-cpus [*] -> [* | n:int]
# The number of CPUs the program may run on, at least 1.
word build-cpus
    128 halloc
    let m in
        0 128 m syscall.sched_getaffinity
        0
        let got count in
            got 0 max for i in
                m i + c@
                let b in 8 for k in b k shr 1 band count + count! end end
            end
            m hfree
            count 1 max
        end
    end
end

#__build_argc [*] -> [* | n:int]
# How many of the program's arguments are the build's own: those before
# a "--".
word __build_argc
    argc 1 - for i in i 1 + arg "--" streq if i 1 + ret end end
    argc
end

#build-arguments [*] -> [* | own sl:ptr]
# The program's arguments after a "--" (a string list; free it with
# strlist_free): what a target hands to a program it runs.
word build-arguments
    strlist_new
    __build_argc
    let sl n in
        argc n - 1 - 0 max for i in sl n 1 + i + arg strlist_push sl! end
        sl
    end
end

global __build_options    # the names build-option was asked for (0: none)

#build-option [*, name_addr:ptr | name_len:int] -> [*, addr:ptr, len:int | found:flag]
# The value of the argument NAME=VALUE (the last one of that name before a
# "--"), or "" 0.  targets-main takes such an argument only when it was
# asked for before it.
word build-option
    let na nn in
        __build_options @ dup not if drop strlist_new end
        dup na nn strlist_has? not if na nn str_copy strlist_push end
        __build_options!
        "" 0
        let va vn found in
            __build_argc 1 - for i in
                i 1 + arg
                let a an in
                    an nn > a an na nn starts_with? and if
                        a nn + c@ '=' == if a nn + 1 + va! an nn - 1 - vn! 1 found! end
                    end
                end
            end
            va vn found
        end
    end
end

#build-jobs [*] -> [* | n:int]
# The number of compilations to run at once: the program's -j N (also
# -jN, --jobs N, --jobs=N), else 0, compilation-run-all's own choice: the
# number of CPUs, fewer when the free memory is short.
word build-jobs
    0
    let n in
        __build_argc for i in
            i arg
            let a an in
                a an "-j" streq a an "--jobs" streq or if
                    i 1 + arg parse_int if n! else drop end
                elif a an "--jobs=" starts_with? if
                    a 7 + an 7 - parse_int if n! else drop end
                elif a an "-j" starts_with? an 2 > and if
                    a 2 + an 2 - parse_int if n! else drop end
                end
            end
        end
        n 0 max
    end
end

#__build_running [*, list:ptr, from:int, to:int | pid:int] -> [* | c:ptr]
# The compilation of the list (from index from, before index to) running as
# pid, or 0.
word __build_running
    let list from to pid in
        to from - for i in
            list from i + da_get
            dup Compilation.pid@ pid == if ret end
            drop
        end
        0
    end
end

#__build_ended? [*, list:ptr, i:int | next:int] -> [* | flag:flag]
# Compilation i of the list was started (i is below next) and has ended.
word __build_ended?
    let list i next in
        i next >= if 0 ret end
        list i da_get Compilation.pid@ 0 ==
    end
end

#__build_number_after [*, text:ptr, text_len:int, name:ptr | name_len:int] -> [* | n:int]
# The decimal number after the name and spaces in the text; -1 without.
word __build_number_after
    let a n k kn in
        a n k kn index_of
        dup 0 < if drop -1 ret end
        kn +
        let i in
            while i n < if a i + c@ 32 == else 0 end do i 1 + i! end
            i n >= if -1 ret end
            a i + c@ is_digit? not if -1 ret end
            0
            while i n < if a i + c@ is_digit? else 0 end do
                10 * a i + c@ 48 - +
                i 1 + i!
            end
        end
    end
end

#__build_file_number [*, path:ptr, path_len:int, name:ptr | name_len:int] -> [* | n:int]
# __build_number_after in the file; -1 when it cannot be read.
word __build_file_number
    let p pn k kn in
        p pn file_read
        let a n ok in
            ok not if -1 ret end
            a n k kn __build_number_after
            a n str_free
        end
    end
end

#build-memory [*] -> [* | bytes:int]
# The memory the compilations may use: $L2_BUILD_MEMORY (in MB), else what
# the system has available, no more than what is left to the control group
# (a container's limit).
word build-memory
    "L2_BUILD_MEMORY" getenv
    let a n set in
        set if a n parse_int drop dup 0 > if 1048576 * ret end drop end
    end
    "/proc/meminfo" "MemAvailable:" __build_file_number
    dup 0 < if drop 0x7fffffffffffffff else 1024 * end
    "/sys/fs/cgroup/memory.max" "" __build_file_number
    let free limit in
        limit 0 < if free ret end
        # (its file cache is given back when memory is needed)
        limit
        "/sys/fs/cgroup/memory.current" "" __build_file_number 0 max -
        "/sys/fs/cgroup/memory.stat" "inactive_file" __build_file_number 0 max +
        0 max free min
    end
end

#__build_needs [* | c:ptr] -> [* | bytes:int]
# The memory to count for the compilation: about the most l2s takes for a
# program of 75,000 lines (220 MB; 890 MB at -O3).
word __build_needs
    let c in
        c Compilation.opt@ 3 == c Compilation.flags@ "-O3" strlist_has? or if 1073741824 ret end
        c Compilation.debug@ c Compilation.flags@ "--debug" strlist_has? or if 536870912 ret end
        268435456
    end
end

global __build_all        # the list compilation-run-all runs (0: none)
global __build_all_n      # how many of it were started
global __build_signal     # the signal that ended it (0: none)

#__build_kill [*, c:ptr | sig:int] -> [*]
# Sends the signal to the compilation's processes, when it runs.
word __build_kill
    let c sig in
        c Compilation.pid@ dup 0 > if sig kill_tree ignore else drop end
    end
end

#__build_on_signal [* | sig:int] -> [*]
# Ctrl-C, SIGTERM, ... while compilations run: passed on to each of them;
# a second one kills them.
word __build_on_signal
    __build_signal @ if drop SIGKILL else dup __build_signal! end
    let sig in
        __build_all @ if
            __build_all_n @ for i in __build_all @ i da_get sig __build_kill end
        end
    end
end
callback void __build_on_signal(int sig)

const __BUILD_SIGNALS 4

#__build_nth_signal [* | i:int] -> [* | sig:int]
word __build_nth_signal
    dup 0 == if drop SIGINT ret end
    dup 1 == if drop SIGTERM ret end
    2 == if SIGHUP else SIGQUIT end
end

#__build_watch [* | old:ptr] -> [*]
# Takes the signals that end the script (not one it ignores), what was
# done on each kept in old (32 bytes each).
word __build_watch
    let old in
        __BUILD_SIGNALS for i in
            i __build_nth_signal old i 32 * +
            let sig act in
                sig 0 act 8 syscall.rt_sigaction ignore
                act @ 1 != if sig __build_on_signal.cb signal_handle ignore end
            end
        end
    end
end

#__build_unwatch [* | old:ptr] -> [*]
# The signals' actions as they were.
word __build_unwatch
    let old in
        __BUILD_SIGNALS for i in
            i __build_nth_signal old i 32 * + 0 8 syscall.rt_sigaction ignore
        end
    end
end

#__build_reap [*, list:ptr, from:int | to:int] -> [* | n:int]
# Waits for a child to end and takes what it left: how many compilations
# ended (0: the child was none of them).
word __build_reap
    let list from to in
        -1 0 waitpid
        let pid status in
            pid 0 > if
                # (after a signal: what a compiler started and left, as a
                # shell's background command, which ignores SIGINT)
                list from to pid __build_running
                dup if __build_signal @ if pid SIGKILL kill_tree ignore end end
                dup if status exit_code __build_finish 1 else drop 0 end
                ret
            end
            # (no child to wait for: what is still running is lost)
            0
            to from - for i in
                list from i + da_get
                dup Compilation.pid@ if pid __build_finish 1 + else drop end
            end
        end
    end
end

#compilation-run-all [*, list:ptr | jobs:int] -> [* | failed:int]
# Runs the compilations of the list (a dyn_arr of them), up to jobs at
# once, each compiler in its own process, its stdin empty.  With 0 or less
# as many as there are CPUs, and past the first only while the memory
# (build-memory) has room for what each may need.  As they end, each one's
# diagnostics and other output are printed (compilation-print) in the
# list's order, a compilation's once all before it have ended: the output
# is the same however the runs overlap, and a failure stops none of the
# others.  A signal that ends the script (Ctrl-C, SIGTERM, SIGHUP,
# SIGQUIT) is passed on to the compilers and all they started, a second
# one kills them; then the script has it.  The number that failed (not
# run: too).
word compilation-run-all
    0 0 0 -1 0 "/dev/null" O_RDONLY O_CLOEXEC bor 0 open_file 128 halloc
    let list jobs next printed running room used null old in
        jobs 1 < if build-cpus jobs! build-memory room! end
        0 __build_signal! 0 __build_all_n! list __build_all!
        old __build_watch
        begin
            while __build_signal @ 0 == next list da_len < and running jobs < and do
                list next da_get
                let c in
                    room 0 >= running 0 > and if used c __build_needs + room > if break end end
                    c null __build_start if
                        running 1 + running!
                        used c __build_needs + used!
                    end
                    next 1 + next!
                    next __build_all_n!
                    # (a signal that came while it was started)
                    __build_signal @ if c __build_signal @ __build_kill end
                end
            end
            while __build_signal @ 0 == if list printed next __build_ended? else 0 end do
                list printed da_get compilation-print
                printed 1 + printed!
            end
            running 0 == if break end
            running list 0 next __build_reap - running!
            0
            next for i in list i da_get dup Compilation.pid@ if __build_needs + else drop end end
            used!
        again
        0 __build_all!
        old __build_unwatch
        old hfree
        null 0 >= if null close ignore end
        __build_signal @ if
            __build_signal @ raise ignore
        end
        0
        list da_len for i in list i da_get compilation-ok? not if 1 + end end
    end
end

# ---------------------------------------------------------------------------
#  Helpers for build scripts: processes, file times, globs, copies
# ---------------------------------------------------------------------------

#build-run [* | sl:ptr] -> [* | code:int]
# Runs the command of the string list (the program first, looked up in the
# PATH; no shell) and waits for it: its exit code (127 when it cannot
# start).
word build-run
    __build_command dup cmd_run swap cmd_free
end

#build-sh [*, addr:ptr | len:int] -> [* | code:int]
# Runs a shell command line (/bin/sh -c) and waits for it: its exit code.
word build-sh run_shell end

#build-list-free [* | sl:ptr] -> [*]
# Frees a string list and its strings (build-glob's, a target's).
word build-list-free __build_sl_free end

#build-mtime [*, addr:ptr | len:int] -> [* | ns:int]
# The file's modification time in nanoseconds since 1970, or -1 when it
# is missing.
word build-mtime
    file_mtime_ns dup 0 < if drop -1 end
end

#build-newest [* | sl:ptr] -> [* | ns:int]
# The newest modification time of the files of the list (build-mtime's
# for each; -1 for an empty list).
word build-newest
    -1
    let sl t in
        sl strlist_len for i in sl i strlist_get build-mtime t max t! end
        t
    end
end

#build-stale? [*, outputs:ptr | inputs:ptr] -> [* | flag:flag]
# The outputs must be made again: one is missing, or one is older than
# one of the inputs (a missing input counts as new).  Both are string
# lists; no outputs is always stale.
word build-stale?
    let outs ins in
        outs strlist_len 0 == if 1 ret end
        0
        ins strlist_len for i in
            ins i strlist_get build-mtime
            dup 0 < if 2drop 1 ret end
            max
        end
        let newest in
            outs strlist_len for i in
                outs i strlist_get build-mtime
                dup 0 < if drop 1 ret end
                newest < if 1 ret end
            end
            0
        end
    end
end

#build-older? [*, path_addr:ptr, path_len:int | inputs:ptr] -> [* | flag:flag]
# The file must be made again from the inputs (a string list): build-stale?
# of it alone.
word build-older?
    let a n ins in
        strlist_new a n strlist_push
        let outs in outs ins build-stale? outs strlist_free end
    end
end

#__build_wild? [*, addr:ptr | len:int] -> [* | flag:flag]
# The text has a glob character (* ? [).
word __build_wild?
    let a n in
        n for i in
            a i + c@
            let ch in ch '*' == ch '?' == or ch '[' == or if 1 ret end end
        end
        0
    end
end

#__build_join [*, dir:ptr, dir_len:int, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
# dir/name, or the name alone for a dir of "" (a new string).
word __build_join
    let d dn a an in
        dn 0 == if a an str_copy else d dn a an path_join end
    end
end

#__build_tree [*, sl:ptr, dir:ptr | dir_len:int] -> [* | sl:ptr]
# Adds the directory (as given) and every directory under it, in name
# order, to the list (new strings); names starting with '.' are skipped.
word __build_tree
    let sl d dn in
        sl d dn str_copy strlist_push sl!
        dn if d dn else "." end listdir
        let dl in
            dl 0 >= if
                dl dl_len for i in
                    dl i dl_name
                    let na nn in
                        na c@ '.' != dl i dl_type DT_DIR == and if
                            d dn na nn __build_join
                            let pa pn in
                                sl pa pn __build_tree sl!
                                pa pn str_free
                            end
                        end
                    end
                end
                dl dl_free
            end
        end
        sl
    end
end

#__build_glob_step [*, paths:ptr, part_addr:ptr | part_len:int] -> [* | paths:ptr]
# The paths one part of a pattern further: "**" each directory at any depth
# under each path, a part with glob characters the names in each path
# that match it (not names starting with '.', unless the part does), any
# other part the path with the part added.  The list given is freed.
word __build_glob_step
    let paths p pn in
        strlist_new
        let out in
            paths strlist_len for i in
                paths i strlist_get
                let d dn in
                    p pn "**" streq if
                        out d dn __build_tree out!
                    elif p pn __build_wild? if
                        dn if d dn else "." end listdir
                        let dl in
                            dl 0 >= if
                                dl dl_len for k in
                                    dl k dl_name
                                    let na nn in
                                        na c@ '.' != p c@ '.' == or
                                        na nn p pn glob_match? and if
                                            out d dn na nn __build_join strlist_push out!
                                        end
                                    end
                                end
                                dl dl_free
                            end
                        end
                    else
                        out d dn p pn __build_join strlist_push out!
                    end
                end
            end
            paths __build_sl_free
            out
        end
    end
end

#build-glob [*, pattern_addr:ptr | pattern_len:int] -> [* | own sl:ptr]
# The paths that exist and match the pattern, as a string list of new
# strings, sorted (free it with build-list-free): the pattern is a
# path whose parts may have * ? and [...] (glob_match?'s, within one part)
# or be "**" (any number of directories): "src/*.sl", "**/*.sl",
# "/usr/include/sys/*.h".  A part with glob characters matches no name
# starting with '.' unless it starts with '.' itself.
word build-glob
    let a n in
        strlist_new
        a n is_absolute? if "/" else "" end str_copy strlist_push
        a n 47 split_char
        let parts in
            parts strlist_len for i in
                parts i strlist_get
                let p pn in
                    pn if p pn __build_glob_step end
                end
            end
            parts strlist_free
        end
        # (what is left: the paths that exist, each once)
        strlist_new
        let paths out in
            paths strlist_len for i in
                paths i strlist_get
                let pa pn in
                    pn 0 > pa pn exists? and out pa pn strlist_has? not and if
                        out pa pn str_copy strlist_push out!
                    end
                end
            end
            paths __build_sl_free
            out strlist_sort
        end
    end
end

#build-copy [*, from_addr:ptr, from_len:int, to_addr:ptr | to_len:int] -> [* | res:int]
# Copies the file (copy_file: its contents and permission bits), making
# the target's directory when it is missing; into a directory, under the
# file's own name.  0, or a negative errno.
word build-copy
    let f fn t tn in
        t tn is_dir? if t tn f fn path_base path_join else t tn str_copy end
        let da dn in
            da dn path_dir mkdir_p
            dup 0 < if da dn str_free ret end
            drop
            f fn da dn copy_file
            da dn str_free
        end
    end
end
must-use

# ---------------------------------------------------------------------------
#  Targets
# ---------------------------------------------------------------------------
#
#   targets-new
#   "lib" q( build-lib ) target-add
#       "src/lib.sl" target-input "build/libx.a" target-output
#   "app" q( build-app ) target-add "lib" target-dep
#       "src/*.sl" build-glob target-inputs "build/app" target-output
#   "clean" q( "build" rm_tree ) target-add
#   dup targets-main exit                 # the targets the command line names
#
# A target has a name, a quotation [*] -> [* | code] that makes it (0 for
# one that only groups its dependencies), dependencies (other targets'
# names), and files: inputs and outputs.  target-compile adds one made by a
# compilation instead, whose source files are its inputs and whose output
# is its output.  Running a target runs its dependencies first, in the
# order given, each target once; compilations next to each other in that
# order run at once (compilation-run-all with build-jobs).  A target with
# outputs is up to date, and skipped, when none of its dependencies ran and
# no output is missing or older than an input (build-stale?) or than what a
# dependency made; a group when none of its dependencies ran; any other
# always runs.  The first code that is not 0 stops the run.  target-dep,
# target-input, target-inputs, target-output and target-force add to the
# target added last.  A run prints "[build] NAME" for each target it runs,
# and "[build] NAME is up to date" for one it was asked for and skips.

struct BuildTarget
    field name ptr
    field name_len i64
    field fn ptr
    field compilation ptr
    field force i64
    field deps ptr
    field inputs ptr
    field outputs ptr
    field state i64
end

#targets-new [*] -> [* | own t:ptr]
# An empty target table.
word targets-new 16 da_new end

#target-add [*, own t:ptr, name_addr:ptr, name_len:int | fn:Quot] -> [* | own t:ptr]
# Adds a target named name, made by the quotation fn [*] -> [* | code]
# (0: nothing to run but its dependencies).
word target-add
    let t na nn fn in
        BuildTarget.size halloc
        dup BuildTarget.size memzero
        dup BuildTarget.name.offset + na nn __build_put
        dup fn BuildTarget.fn!
        dup strlist_new BuildTarget.deps!
        dup strlist_new BuildTarget.inputs!
        dup strlist_new BuildTarget.outputs!
        t swap da_push
    end
end

#__build_last [*, t:ptr, offset:int, addr:ptr | len:int] -> [* | t:ptr]
# Adds a copy of the string to the list at the offset of the target added
# last.
word __build_last
    let t off a n in
        t da_len 0 == if "build: target-dep, target-input or target-output before target-add" die end
        t da_last off a n __build_add drop
        t
    end
end

#target-dep [*, t:ptr, name_addr:ptr | name_len:int] -> [* | t:ptr]
# The last target depends on the target named name.
word target-dep BuildTarget.deps.offset -rot __build_last end

#target-input [*, t:ptr, path_addr:ptr | path_len:int] -> [* | t:ptr]
# A file the last target is made from.
word target-input BuildTarget.inputs.offset -rot __build_last end

#target-output [*, t:ptr, path_addr:ptr | path_len:int] -> [* | t:ptr]
# A file the last target makes.
word target-output BuildTarget.outputs.offset -rot __build_last end

#target-force [* | t:ptr] -> [* | t:ptr]
# The last target runs whatever its files' times say.
word target-force
    let t in
        t da_len if t da_last 1 BuildTarget.force! end
        t
    end
end

#targets-force [* | t:ptr] -> [* | t:ptr]
# target-force for every target added so far.
word targets-force
    let t in
        t da_len for i in t i da_get 1 BuildTarget.force! end
        t
    end
end

#target-compile [*, own t:ptr, name_addr:ptr, name_len:int | own c:ptr] -> [* | own t:ptr]
# Adds a target named name made by the compilation: its source files are
# inputs, its output is the output (its directory made when missing).  What
# the files import, and the compiler, are inputs to add; when their
# compile-time code reads the environment (getenv), target-force makes the
# compiler look each time (its cache knows the variables).  The table's
# targets-free frees the compilation.
word target-compile
    let t na nn c in
        t na nn 0 target-add t!
        t da_last c BuildTarget.compilation!
        c Compilation.files@
        let files in
            files strlist_len for i in t files i strlist_get target-input drop end
        end
        c Compilation.output.offset + __build_get
        let oa on in on if t oa on target-output drop end end
        t
    end
end

#target-inputs [*, t:ptr | own sl:ptr] -> [* | t:ptr]
# Each string of the list an input of the last target; the list (a
# build-glob's) is freed.
word target-inputs
    let t sl in
        sl strlist_len for i in t sl i strlist_get target-input drop end
        sl build-list-free
        t
    end
end

#target-find [*, t:ptr, name_addr:ptr | name_len:int] -> [* | target:ptr]
# The target named name, or 0.
word target-find
    let t na nn in
        t da_len for i in
            t i da_get
            dup BuildTarget.name.offset + __build_get na nn streq if ret end
            drop
        end
        0
    end
end

#__build_say [*, target:ptr, addr:ptr | len:int] -> [*]
# "[build] NAME" and the text, a line on stdout.
word __build_say
    let g a n in
        64 strbuf_new "[build] " strbuf_append
        g BuildTarget.name.offset + __build_get strbuf_append
        a n strbuf_append 10 strbuf_append_char
        dup strbuf_str write_buf strbuf_free
    end
end

# A target's state: 0 not yet seen, 1 being made (its dependencies), 2 made
# by this run, 3 up to date, 4 waiting: a compilation to run with those
# next to it.
global __build_waiting    # the targets of state 4, in order (0: none yet)

#__build_name [* | target:ptr] -> [*, addr:ptr | len:int]
# The target's name.
word __build_name BuildTarget.name.offset + __build_get end

#__build_touch [* | sl:ptr] -> [*]
# The files' modification times are now: the compiler leaves an output that
# would be the same as it was, its time too, and it would stay older than
# what it is made from.
word __build_touch
    let sl in
        sl strlist_len for i in
            sl i strlist_get 0 _fs_cpath
            let path in path 0 > if -100 path 0 0 syscall.utimensat drop end end
        end
    end
end

#__build_compile [*] -> [* | code:int]
# Runs the compilations of the waiting targets, at once: 0, or the first
# status that is not.
word __build_compile
    __build_waiting @
    let all in
        all dup if da_len end 0 == if 0 ret end
        all da_len da_new
        let list in
            all da_len for i in
                all i da_get
                let g in
                    g "" __build_say
                    g BuildTarget.outputs@ strlist_len for k in
                        g BuildTarget.outputs@ k strlist_get path_dir mkdir_p ignore
                    end
                    list g BuildTarget.compilation@ da_push list!
                end
            end
            list build-jobs compilation-run-all ignore
            list da_free
        end
        0
        let code in
            all da_len for i in
                all i da_get
                let g in
                    g 2 BuildTarget.state!
                    g BuildTarget.compilation@ compilation-ok? if g BuildTarget.outputs@ __build_touch end
                    code 0 == if g BuildTarget.compilation@ compilation-status code! end
                end
            end
            all da_clear drop
            code
        end
    end
end

#__build_made_at [*, t:ptr | target:ptr] -> [* | ns:int]
# The newest modification time of what the target made: its outputs, a
# group's its dependencies' (-1: no file).
word __build_made_at
    let t g in
        g BuildTarget.outputs@ strlist_len if g BuildTarget.outputs@ build-newest ret end
        -1
        g BuildTarget.deps@ strlist_len for i in
            t t g BuildTarget.deps@ i strlist_get target-find __build_made_at max
        end
    end
end

#__build_group? [* | target:ptr] -> [* | flag:flag]
# The target only groups its dependencies.
word __build_group? dup BuildTarget.fn@ 0 == swap BuildTarget.compilation@ 0 == and end

#__build_current? [*, t:ptr | target:ptr] -> [* | flag:flag]
# The target, its dependencies made, need not run (see above).
word __build_current?
    let t g in
        -1
        let made in
            g BuildTarget.deps@ strlist_len for i in
                t g BuildTarget.deps@ i strlist_get target-find
                let d in
                    d BuildTarget.state@ 2 == if 0 ret end
                    t d __build_made_at made max made!
                end
            end
            g BuildTarget.outputs@ strlist_len 0 == if g __build_group? ret end
            g BuildTarget.force@ if 0 ret end
            g BuildTarget.outputs@ g BuildTarget.inputs@ build-stale? if 0 ret end
            g BuildTarget.outputs@ strlist_len for i in
                g BuildTarget.outputs@ i strlist_get build-mtime made < if 0 ret end
            end
            1
        end
    end
end

#__build_make [*, t:ptr | target:ptr] -> [* | code:int]
# Makes the target after its dependencies (see above): 0, or the first
# code that is not.  A compilation may be left waiting (__build_compile
# runs it).
word __build_make
    let t g in
        g BuildTarget.state@ 2 >= if 0 ret end
        g BuildTarget.state@ 1 == if
            "build: target " g __build_name str_cat " depends on itself" str_cat eputs
            2 ret
        end
        g 1 BuildTarget.state!
        0
        let waits in
            g BuildTarget.deps@ strlist_len for i in
                g BuildTarget.deps@ i strlist_get
                let da dn in
                    t da dn target-find
                    let d in
                        d 0 == if
                            "build: target " g __build_name str_cat
                            " depends on '" str_cat da dn str_cat "', which is no target" str_cat eputs
                            2 ret
                        end
                        t d __build_make
                        dup if ret end
                        drop
                        d BuildTarget.state@ 4 == if 1 waits! end
                    end
                end
            end
            waits if __build_compile dup if ret end drop end
        end
        t g __build_current? if g 3 BuildTarget.state! 0 ret end
        g BuildTarget.compilation@ if
            __build_waiting @ dup not if drop 16 da_new end
            g da_push __build_waiting!
            g 4 BuildTarget.state!
            0 ret
        end
        # (the compilations before it in the order first)
        __build_compile dup if ret end drop
        g 2 BuildTarget.state!
        g __build_group? if 0 ret end
        g "" __build_say
        g BuildTarget.fn@ qcall
        dup if
            "build: target " g __build_name str_cat " failed (status " str_cat
            2 pick int>str str_cat ")" str_cat eputs
        end
    end
end

#targets-run [*, t:ptr, name_addr:ptr | name_len:int] -> [* | code:int]
# Makes the target named name and its dependencies: 0, the first code that
# was not, or 2 when there is no such target.
word targets-run
    let t na nn in
        t na nn target-find
        let g in
            g 0 == if "build: no target '" na nn str_cat "'" str_cat eputs 2 ret end
            t g __build_make
            dup if
                # (what still waits is left)
                __build_waiting @ dup if da_clear end drop
                ret
            end
            drop __build_compile
            g BuildTarget.state@ 3 == if g " is up to date" __build_say end
        end
    end
end

#targets-list [* | t:ptr] -> [*]
# Prints the targets' names, a line each, the first (the default) first.
word targets-list
    let t in
        t da_len for i in t i da_get __build_name puts end
    end
end

#__build_option_known? [*, addr:ptr | len:int] -> [* | flag:flag]
# The argument NAME=VALUE is one build-option was asked for.
word __build_option_known?
    let a an in
        __build_options @ 0 == if 0 ret end
        __build_options @ strlist_len for i in
            __build_options @ i strlist_get
            let na nn in
                an nn > a an na nn starts_with? and if a nn + c@ '=' == if 1 ret end end
            end
        end
        0
    end
end

#targets-main [* | own t:ptr] -> [* | code:int]
# Makes the targets the command line names, in order, else the first
# target added: its arguments before a "--" that are neither options (-j
# N's value neither) nor NAME=VALUE.  -f (--force) runs them and their
# dependencies whatever is up to date; --list prints the names instead.  A
# NAME=VALUE that build-option was not asked for is an error (2).  0, or
# the first code that was not.  The table is freed.
word targets-main
    0 0 __build_argc
    let t named code n in
        n 1 - for k in
            k 1 + arg
            let a an in
                a an "-f" streq a an "--force" streq or if t targets-force drop end
                a an "-" starts_with? not a an "=" index_of 0 > and if
                    a an __build_option_known? not if
                        "build: no option '" ewrite_buf a an ewrite_buf "'" eputs 2 code!
                    end
                end
            end
        end
        n 1 - for k in
            k 1 + arg
            let a an in
                code 0 != if
                elif a an "--list" streq if t targets-list 1 named!
                elif a an "-" starts_with? a an "=" index_of 0 > or if
                elif k 0 > k arg "-j" streq k arg "--jobs" streq or and if
                else
                    t a an targets-run code! 1 named!
                end
            end
        end
        code named or not t da_len and if
            t 0 da_get __build_name let na nn in t na nn targets-run code! end
        end
        t targets-free
        code
    end
end

#targets-free [* | t:ptr] -> [*]
# Frees the target table (not the quotations).
word targets-free
    let t in
        t da_len for i in
            t i da_get
            let g in
                g BuildTarget.name.offset + __build_drop_str
                g BuildTarget.deps@ __build_sl_free
                g BuildTarget.inputs@ __build_sl_free
                g BuildTarget.outputs@ __build_sl_free
                g BuildTarget.compilation@ dup if compilation-free else drop end
                g hfree
            end
        end
        t da_free
    end
end
