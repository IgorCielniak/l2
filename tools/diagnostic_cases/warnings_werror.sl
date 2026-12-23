# flags: -W all --Werror
import stdlib.sl
word dup2 1 end
word dup2 2 end
word probe match [a] => 1 [a] => 2 end end compile-only
word note-it "just so you know" ct-diagnostic-note "careful" ct-diagnostic-warning end compile-only
compile-time note-it
word main 0 end
