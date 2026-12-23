# Compile-time words no other test calls.  control.sl: ct-if-open (an
# `unless` that compiles a `not` and opens an if frame), block-opener (so
# that `end` closes it, also inside loops and other blocks),
# ct-if-open-with-end (an if frame whose end label is given: `else` jumps
# there), if-base (the plain if, with else), control-override (a new
# `else` the parser hands `else` to: it compiles a call that prints
# "(else) " where an else branch starts).  lambda.sl: lambda-append-generated-definition (a
# `square: NAME` form defining NAME at the end of the input).  meta.sl:
# meta-runtime-get-source-embedded (a definition's text from the catalog
# --source-embed puts in the program; 0 0 for a name it does not have) and
# ct-executing? (1 at compile time, and as CT in main: 0 in a running
# program, 1 under --ct-run-main and --script).
import stdlib.sl
import control.sl
import lambda.sl
import meta.sl

#else-taken [*] -> [*]
# Marks an else branch run.
word else-taken "(else) " write_buf end

#unless [*] -> [*]
# Compile time: like `if`, for a zero flag.
word unless
    "word" "not" ct-op-emit
    ct-if-open
end
immediate
compile-only
block-opener unless

#if-ending [*] -> [*]
# Compile time: `if` whose frame ends at a label of its own.
word if-ending
    "if_end" ct-label-new ct-if-open-with-end
end
immediate
compile-only
block-opener if-ending

# control.sl's `else`, then a call of else-taken at the start of the else
# branch.
word else
    ct-control-pop >r
    r@ "end" ct-control-get? dup nil? if-base
        drop "if_end" ct-label-new
    end
    dup "jump" swap ct-op-emit
    r@ "false" ct-control-get? "label" swap ct-op-emit
    "else" ct-control-frame-new
    swap "end" swap ct-control-set
    dup "end" ct-control-get? "label" swap ct-control-add-close-op
    ct-control-push
    r> drop
    "word" "else-taken" ct-op-emit
end
immediate
compile-only
control-override else

#square: [*] -> [*]
# Compile time: `square: NAME` defines NAME as `dup *`, at the end of the
# input.
word square:
    ct-parser-consume
    dup token-lexeme swap
    `dup *` syntax>list swap
    lambda-append-generated-definition
end
immediate
compile-only

square: sq

#classify [* | n] -> [*]
# Prints "zero" or "nonzero" (unless and else).
word classify
    unless "zero" puts else "nonzero" puts end
end

#sign [* | n] -> [*]
# Prints -, 0 or + (if-ending, if-base, else).
word sign
    dup 0 < if-ending drop "-" puts else
        0 == if-base "0" puts else "+" puts end
    end
end

word controls
    0 classify 5 classify
    -3 sign 0 sign 7 sign
    # unless in a loop (on the counter's parity), closed by its own end
    0 4 for r@ 2 % unless 1 + else 10 + end end puti cr
    # an if-base with no else: nothing marked
    1 if-base "if-base" puts end
end

word source_probe
    1 2 +
end

word sources
    "source_probe" meta-runtime-get-source-embedded write_buf cr
    "no_such_word" meta-runtime-get-source-embedded puti 32 putc puti cr
    ct-executing? CT == puti cr
end

#ct-probe [*] -> [*]
# ct-executing? is 1 in a compile-time word.
word ct-probe ct-executing? 1 == static-assert end compile-only
compile-time ct-probe

word main
    controls
    6 sq puti cr
    sources
    0
end
