# eval.sl: L2 text compiled and run while the program runs, by l2s's
# library (build/libl2s.a, made by tools/build_libl2s.sh), which l2s links
# into a program that uses these words (L2S_LIB names another: e.g.
# build/libl2s-full.a, the library with libs/l2.h's l2_cli, from
# ./build.sh libl2s-full).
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

#eval_guard [*] -> [*, depth, push, pop, caught, msg | free]
# What eval runs eval'd code under, so that a throw the code does not
# catch ends that eval (eval-ok? 0, the error told), not the program: word
# pointers to the words that give how many tries run, enter a try (its
# record), leave it, give the error a throw left, its message and free it.
# An exception library defines its own over this one (except.sl does);
# this one's are all 0: no guard.
priority -1
word eval_guard 0 0 0 0 0 0 end

#_eval_text [*, a:ptr | n:int] -> [* | flag:flag]
:asm _eval_text {
extern l2s_eval
    call l2s_eval
}
;

#_eval_file [*, path:ptr | n:int] -> [* | flag:flag]
:asm _eval_file {
extern l2s_eval_file
    call l2s_eval_file
}
;

#eval [*, a:ptr | n:int] -> [* | flag:flag]
# The text compiled and run: what it leaves and 1, or 0 alone when an
# error ended it.
word eval &eval_guard drop _eval_text end

#eval-file [*, path:ptr | n:int] -> [* | flag:flag]
# The file's text compiled and run, as eval.
word eval-file &eval_guard drop _eval_file end

#eval-ok? [*] -> [* | flag:flag]
# The last eval ended without an error.
:asm eval-ok? {
extern l2s_eval_ok
    call l2s_eval_ok
}
;

#compile-word [*, a:ptr | n:int] -> [* | xt:ptr]
# The text compiled, not run: xt runs its top-level code (call it with
# call); 0 when an error ended it.  Its definitions stay, as an eval's.
:asm compile-word {
extern l2s_compile_word
    call l2s_compile_word
}
;

#jit-asm [*, a:ptr | n:int] -> [* | addr:ptr]
# Assembly (NASM syntax, l2s's own assembler) placed in executable
# memory: the address of its first instruction (0: it cannot be
# assembled).  Labels it does not define are the session's words (w_NAME),
# the runtime's and C functions.
:asm jit-asm {
extern l2s_jit_asm
    call l2s_jit_asm
}
;
