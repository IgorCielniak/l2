# eval.sl: L2 text compiled and run while the program runs, by l2s's
# library (build/libl2s.a, made by tools/build_libl2s.sh), which l2s links
# into a program that uses these words (L2S_LIB names another: e.g.
# build/libl2s-l2.a, the library without its C API, from make libl2s-l2).
#
# The text is compiled into memory by l2s itself and runs as native code on
# the caller's stacks: what it leaves is on the caller's stack.  One session
# is kept for the program's life: the words a text defines stay for the
# texts after it, and the program's own words are there too when it is
# built with --source-embed (its text read again) or --word-table.  An
# error in the text (its message printed as l2s prints it) ends that eval,
# not the program: what the text had defined is undone and the stack is as
# it was.  Eval'd code may itself import eval.sl and eval.  The session is
# locked while an eval runs: evals from several threads run one at a time.

#eval [*, a | n] -> [* | flag]
# The text compiled and run: what it leaves and 1, or 0 alone when an
# error ended it.
:asm eval {
extern l2s_eval
    call l2s_eval
}
;

#eval-file [*, path | n] -> [* | flag]
# The file's text compiled and run, as eval.
:asm eval-file {
extern l2s_eval_file
    call l2s_eval_file
}
;

#eval-ok? [*] -> [* | flag]
# The last eval ended without an error.
:asm eval-ok? {
extern l2s_eval_ok
    call l2s_eval_ok
}
;

#compile-word [*, a | n] -> [* | xt]
# The text compiled, not run: xt runs its top-level code (call it with
# call); 0 when an error ended it.  Its definitions stay, as an eval's.
:asm compile-word {
extern l2s_compile_word
    call l2s_compile_word
}
;

#jit-asm [*, a | n] -> [* | addr]
# Assembly (NASM syntax, l2s's own assembler) placed in executable
# memory: the address of its first instruction (0: it cannot be
# assembled).  Labels it does not define are the session's words (w_NAME),
# the runtime's and C functions.
:asm jit-asm {
extern l2s_jit_asm
    call l2s_jit_asm
}
;
