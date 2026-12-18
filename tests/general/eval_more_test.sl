# eval.sl's words no other test calls (l2s's library, linked through
# use_l2): eval-ok? after an eval that worked and one an error ended (the
# stack as it was); eval-file (a file this test writes: its words stay for
# the evals after it; a file that does not exist); compile-word (the text
# compiled, not run: its xt runs it, again and again; its definitions stay;
# 0 for a text with an error); jit-asm (assembly placed in executable memory
# and called; 0 for text that is not assembly).  The errors' messages go
# to stderr.
import stdlib.sl
import str.sl
import fs.sl
import process.sl
import eval.sl

word evals
    "6 7 *" eval puti 32 putc puti 32 putc eval-ok? puti cr
    depth
    "1 2 nosuchword" eval puti 32 putc
    eval-ok? puti 32 putc
    depth 1 - == puti cr
    "3" eval drop eval-ok? puti 32 putc puti cr
end

word files
    "/tmp/l2_eval_more_" getpid int>str str_cat ".sl" str_cat
    with p n in
        p @ n @
        "word tripled 3 * end\n5 tripled\n" file_write drop
        p @ n @ eval-file puti 32 putc puti 32 putc eval-ok? puti cr
        "4 tripled" eval drop puti cr
        p @ n @ unlink drop
        p @ n @ eval-file puti 32 putc eval-ok? puti cr
        p @ n @ str_free
    end
end

word compiled
    "2 3 +" compile-word
    with xt in
        xt @ 0 != puti 32 putc
        xt @ call puti 32 putc xt @ call puti cr
    end
    "word sq dup * end" compile-word call
    "7 sq" eval drop puti cr
    "nosuchword2" compile-word puti 32 putc eval-ok? puti cr
end

word assembled
    "mov rax, [r12]\nadd rax, rax\nmov [r12], rax\nret\n" jit-asm
    with code in
        code @ 0 != puti 32 putc
        21 code @ call puti 32 putc 100 code @ call puti cr
    end
    "this is not an instruction\n" jit-asm puti cr
end

word main evals files compiled assembled 0 end
