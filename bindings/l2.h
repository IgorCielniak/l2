#ifndef L2_H
#define L2_H

#include <stdint.h>
#include <stddef.h>

/*
 * L2 runtime library — public C API.
 *
 * Formerly named "l2eval.h" back when the library only exposed the eval
 * helpers.  The library now also provides runtime compilation, a compile
 * event bus, and other runtime helpers.  A backward-compatible shim
 * "l2eval.h" still forwards to this header.
 *
 * The contract
 *
 *   Results.  Eval results are 64-bit integers copied out to the caller
 *   (l2_eval_ex, l2_ctx_eval); nothing the caller receives points into
 *   libl2's memory except the functions l2_compile and l2_jit_from_asm
 *   return, which stay valid until l2_release / l2_jit_release.
 *
 *   Errors.  A failing eval (a compile error, or a failure while it ran) is
 *   reported on stderr in the compiler's diagnostic format and returns
 *   L2_EVAL_STATUS_ERROR (l2_eval_ex, l2_ctx_eval) or -1 with
 *   l2_eval_last_failed() nonzero (l2_eval).  It does not end the process.
 *
 *   State.  l2_eval / l2_eval_ex share one context: definitions an eval
 *   makes stay for the next one.  An l2_ctx is a context of its own.
 *
 *   Threads.  The compiler's state is process-wide.  The l2_ctx functions
 *   take one lock, so contexts may be used from any thread; their evals run
 *   one at a time.  The other functions take no lock: call them from one
 *   thread, or hold your own lock around them.
 */

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Run the compiler's command line from C, as the l2s program
 * would: argv[0] is the program's name.  It runs in a
 * child of the host, so a failed compile returns its status (non-zero)
 * and the host goes on.  Returns 0 on success.  libl2.so has it; the
 * static libl2.a, for L2 programs, does not (./build.sh libl2s-full builds
 * build/libl2s-full.a, which does).
 */
int l2_cli(int argc, char **argv);

/*
 * Builds: the compiler run on sources in memory, its diagnostics handed
 * over as structs.  Like l2_cli, in libl2.so and libl2s-full.a only.
 *
 *   l2_build *b = l2_build_new();
 *   l2_build_source(b, "main.sl", text, -1);   the program
 *   l2_build_source(b, "util.sl", util, -1);   what it imports by that name
 *   l2_build_option(b, "-O2");
 *   l2_build_option(b, "-o"); l2_build_option(b, "app");
 *   if (l2_build_run(b) != 0) {
 *       l2_diagnostic d;
 *       for (int i = 0; l2_build_diag(b, i, &d); i++)
 *           printf("%s:%ld: %s\n", d.path, d.line, d.message);
 *   }
 *   l2_build_free(b);
 *
 *   l2_build_new()          a build of nothing yet
 *   l2_build_option(b, s)   one argument of l2s's command line ("-o" and its
 *                           value are two)
 *   l2_build_source(b, name, text, len)
 *                           a source: the first is the program, the others
 *                           are read in place of the files of their names
 *                           (a relative name is one in the current
 *                           directory).  The text is copied; len -1: up to
 *                           its NUL.  text NULL: the file itself.
 *   l2_build_set_timeout(b, ms)
 *                           a run that takes longer is killed (0, the
 *                           default: none is)
 *   l2_build_run(b)         compiles: l2s's exit status (0: no error), 128
 *                           and the signal's number when it crashed, -1 when
 *                           it could not be started, -2 when its time was up
 *   l2_build_diag_count(b)  how many diagnostics the last run gave
 *   l2_build_diag(b, i, &d) the one of number i (from 0): 1, or 0 when there
 *                           is none
 *   l2_build_output(b, &len)
 *                           what else the run wrote (with --emit-asm -o -
 *                           the assembly, output of compile-time code), a C
 *                           string; len may be NULL
 *   l2_build_free(b)        the build goes (NULL is fine)
 *
 * The strings stay valid until the build's next run or its end.  A build can
 * run again, with more options and sources.
 *
 * The compile runs in a child process: a crash, an exit or an endless loop
 * in the program's compile-time code does not reach the host, nor do the
 * host's evals reach the compile.  Compile-time code runs with the host's
 * rights: this is no sandbox.  l2_build_run waits for the child, and evals
 * and builds of other threads wait for it.
 */
typedef struct l2_build l2_build;
typedef struct {
	const char *severity;   /* "error", "warning", ... */
	const char *code;       /* "emission-unknown-word"; "" when it has none */
	const char *message;
	const char *path;       /* NULL: of no place */
	const char *json;       /* all of it, as --diagnostics-format json writes it */
	int64_t line;           /* from 1 */
	int64_t column;
	int64_t length;
} l2_diagnostic;
l2_build *l2_build_new(void);
int l2_build_option(l2_build *b, const char *option);
int l2_build_source(l2_build *b, const char *name, const char *text, long len);
void l2_build_set_timeout(l2_build *b, int ms);
int l2_build_run(l2_build *b);
int l2_build_diag_count(l2_build *b);
int l2_build_diag(l2_build *b, int i, l2_diagnostic *out);
const char *l2_build_output(l2_build *b, long *len);
void l2_build_free(l2_build *b);

typedef enum {
	L2_EVAL_STATUS_OK = 0,
	L2_EVAL_STATUS_ERROR = 1
} l2_eval_status_t;

/*
 * Evaluate source and return its integer result without narrowing.
 * On success, writes the top integer value to `out_result`, or 0 if the
 * source leaves no value. A non-integer result or evaluation failure returns
 * L2_EVAL_STATUS_ERROR. A valid negative integer, including -1, is success.
 */
l2_eval_status_t l2_eval_ex(const char *source, long source_len, int64_t *out_result);

/*
 * Legacy scalar API. Narrows the result to int and uses -1 for errors, so
 * some valid results are ambiguous; use l2_eval_ex for full-width results.
 * `source` points to UTF-8 bytes and `source_len` is the byte length.
 * Returns the top integer result produced by the evaluated source when one is
 * left on the compile-time stack.
 * Returns 0 when the source leaves no result.
 */
int l2_eval(const char *source, long source_len);

/*
 * Convenience wrapper for null-terminated C strings.
 */
int l2_eval_cstr(const char *source);

/*
 * Nonzero when the last l2_eval / l2_eval_cstr failed (a compile error or a
 * failure while it ran): tells a failure apart from a result of -1.
 */
int l2_eval_last_failed(void);

/* A mark of the session's definitions, and the definitions made between two
 * marks taken away: later evals do not see them, and see the ones they hid
 * again; compiled code calling them keeps calling them.  l2_words_forget
 * returns how many. */
long l2_words_mark(void);
long l2_words_forget(long from, long to);

/*
 * Contexts: each keeps its own definitions between evals.  The calls are
 * thread-safe (one lock; evals run one at a time).
 *
 *   l2_ctx_new()                       a new, empty context (NULL when out of
 *                                      memory); the stdlib is imported by the
 *                                      source as usual (`import stdlib.sl`)
 *   l2_ctx_eval(ctx, src, len, &out)   as l2_eval_ex, in that context
 *   l2_ctx_set_sandbox(ctx, on)        refuse, in code outside the stdlib,
 *                                      :asm definitions, extern, cimport, C
 *                                      calls, syscall, call and jmp (the
 *                                      eval-sandboxed error).  It keeps
 *                                      eval'd code from reaching the system
 *                                      directly; it does not make memory
 *                                      access safe (`!` can still write
 *                                      anywhere).
 *   l2_ctx_free(ctx)                   the context goes (NULL is fine)
 */
typedef struct l2_ctx l2_ctx;
l2_ctx *l2_ctx_new(void);
l2_eval_status_t l2_ctx_eval(l2_ctx *ctx, const char *source, long source_len, int64_t *out_result);
void l2_ctx_set_sandbox(l2_ctx *ctx, int on);
void l2_ctx_free(l2_ctx *ctx);

/*
 * Evaluate L2 source using the caller's data stack as input/output.
 * `stack_top_addr` must be the data stack pointer (r12) before pushing the
 * third argument (after the source addr + len are already on the stack).
 * The current data stack is imported as integers, the L2 source runs, and the
 * full resulting stack is written back to the runtime stack.
 * Values are exported as:
 *  - integers: one cell
 *  - strings/tokens: addr + len (two cells)
 */
void eval_env(const char *source, long source_len, long stack_top_addr);

/*
 * Evaluate the L2 file at `path` (`path_len` bytes, not NUL-terminated) like
 * `eval`: its results are pushed on the caller's data stack.  `here` and
 * diagnostics name the file, and its relative imports are found next to it.
 * Called from L2 as `"prog.sl" eval_file` (extern eval_file 2 0).
 */
void eval_file(const char *path, long path_len);

/*
 * Program mode on (1) or off (0, the default): eval'd code then runs as a
 * compiled program would.  Output of its compile-time code goes to stderr
 * (it is the compiler's, not the program's), and its data and bss start as
 * declared when the program runs (what compile-time code did to globals is
 * undone).  A bss replaced with ct-output-set-bss gets its own layout.
 */
void l2_eval_program_mode(long on);

/*
 * Compile the program in `source` and run its main in a child process, with
 * the default action for the signals the host handles.  Returns the exit
 * status a shell gives for that program built by l2s: the value main leaves
 * on top (0: none) or exit's, its low byte; 70 after an error nothing
 * caught; 128 and the signal's number when a signal ended it.  1 also when
 * the source cannot be built or has no main, -1 when it is NULL or its
 * length is below 0.
 */
long l2_eval_program(const char *source, long source_len);

/*
 * Compile a self-contained L2 snippet at runtime into an executable
 * function.  The returned pointer refers to native code that follows the
 * standard L2 calling convention:
 *   - r12 is the data-stack pointer (grows downward, 8-byte cells)
 *   - the function pops its inputs from r12 and pushes its outputs to r12
 *   - control returns via `ret`
 *
 * Use `l2_release()` to free the executable memory when the function is
 * no longer needed.  Returns NULL on failure.
 */
void *l2_compile(const char *source, long source_len);

/*
 * Convenience wrapper for null-terminated C strings.  See l2_compile.
 */
void *l2_compile_cstr(const char *source);

/*
 * Release memory returned by l2_compile.  Safe to call with NULL.
 */
void l2_release(void *fn_ptr);

/*
 * SysV bridge for invoking any L2 runtime-ABI trampoline (returned
 * by l2_compile or l2_jit_from_asm) from host code, without inline
 * asm on the host side.  Moves `r12_in` into the r12 register, calls
 * `fn`, and returns the resulting r12 value (the new data-stack top).
 *
 * Use this from Python/other bindings so a plain SysV call is enough
 * to invoke L2 native code that follows the r12-in/r12-out convention.
 */
uint64_t l2_invoke_trampoline(void *fn, uint64_t r12_in);

/*
 * The JIT: l2s's own assembler does all three (the names keep their
 * old ks_ prefix).
 *
 *   l2_ks_available()      returns 1 (the assembler is always there).
 *
 *   l2_ks_assemble(src, out_buf, out_len)
 *                          Assembles the given x86-64 asm text into a
 *                          fresh malloc'd byte buffer.  Caller frees
 *                          with free().  Returns 0 on success, -1 on
 *                          failure (diagnostic printed to stderr).
 *
 *   l2_jit_from_asm(src)   Convenience: assemble + install into a
 *                          fresh RX page via W^X.  Returns a function
 *                          pointer callable directly (the asm is
 *                          responsible for the caller's ABI --
 *                          typically L2's r12 in/out for `call`).
 *
 *   l2_jit_release(fn_ptr) Frees a page allocated by l2_jit_from_asm.
 */
int l2_ks_available(void);
int l2_ks_assemble(const char *asm_src, uint8_t **out_buf, size_t *out_len);
void *l2_jit_from_asm(const char *asm_src, long src_len);
void *l2_jit_from_asm_cstr(const char *asm_src);
void l2_jit_release(void *fn_ptr);

#ifdef __cplusplus
}
#endif

#endif
