# lang/during - a global (or any cell) with another value while a block runs
#
#   16 base during  n print-number  end          # base is what it was again
#
#   VALUE ADDRESS during BODY end
#
# The cell at ADDRESS holds VALUE while BODY runs and its old value after it, also when the
# block is left by `break`, `continue`, `ret`, `?ret` or a `throw`.  A name made with `global` or
# `var` is its address; `&x` is that of a local.  The cell is one of 8 bytes, so what has two
# (a str) or less (a field `u8`) is changed by hand.
#
# The body sees the stack as it was before VALUE, and may take from it and leave on it.
# Blocks may lie in each other, on the same cell too.  Other threads see the
# new value as well; for a value of each thread's own take a thread's variable (thread.sl).

import core/core.sl

[*] -> [*]
word during
    ct-parser-current let tpl in
        ct-parser-collect-block not if "unterminated 'during' block (missing 'end')" ct-parser-error end
        let body in
            list-new
            "let __du_v __du_a in __du_a @ let __du_old in defer __du_a __du_old ! end __du_a __du_v !" " " string-split let words in
                words list-length for i in tpl words i list-get token-with-lexeme list-append end
            end
            body list-extend
            tpl "end" token-with-lexeme list-append tpl "end" token-with-lexeme list-append
            ct-parser-inject
        end
    end
end
immediate
compile-only

[*] -> [*]
word __du-register "during" ct-parser-register-block-opener end
immediate
compile-only
__du-register
