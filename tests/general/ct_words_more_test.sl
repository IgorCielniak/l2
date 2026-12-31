# Compile-time words no other test calls.  control.sl: block-word (an
# `unless`, in loops and other blocks too, with the language's else and with
# an `else` of the program's own, which calls a word that prints "(else) "
# where an else branch starts).  lambda.sl: lambda-append-generated-definition (a
# `square: NAME` form defining NAME at the end of the input).  meta.sl:
# meta-runtime-get-source-embedded (a definition's text from the catalog
# --source-embed puts in the program; 0 0 for a name it does not have) and
# ct-executing? (1 at compile time, and as CT in main: 0 in a running
# program, 1 under --ct-run-main and --script).
import stdlib.sl
import core/control.sl
import lang/lambda.sl
import lang/meta.sl

# Marks an else branch run.
[*] -> [*]
word else-taken "(else) " write_buf end

# Like `if`, for a zero flag; `else` goes on with it.
block-word unless as if   word not branch_zero if_false   => label if_false ;

# The language's `else`, with a call of else-taken at the start of its branch.
block-word else after if   jump if_end label if_false word else-taken   => label if_end ;

# Compile time: `square: NAME` defines NAME as `dup *`, at the end of the
# input.
[*] -> [*]
word square:
    ct-parser-consume
    dup token-lexeme swap
    `dup *` syntax>list swap
    lambda-append-generated-definition
end
immediate
compile-only

square: sq

# Prints "zero" or "nonzero" (unless and else).
[* | n:int] -> [*]
word classify
    unless "zero" puts else "nonzero" puts end
end

# Prints -, 0 or +.
[* | n:int] -> [*]
word sign
    dup 0 < if drop "-" puts else
        0 == if "0" puts else "+" puts end
    end
end

word controls
    0 classify 5 classify
    -3 sign 0 sign 7 sign
    # unless in a loop (on the counter's parity), closed by its own end
    0 4 for r@ 2 % unless 1 + else 10 + end end puti cr
    # an unless with no else: nothing marked
    0 unless "unless" puts end
end

word source_probe
    1 2 +
end

word sources
    "source_probe" meta-runtime-get-source-embedded puts
    "no_such_word" meta-runtime-get-source-embedded puti 32 putc as int puti cr
    ct-executing? CT == puti cr
end

# ct-executing? is 1 in a compile-time word.
[*] -> [*]
word ct-probe ct-executing? 1 == static-assert end compile-only
compile-time ct-probe

word main
    controls
    6 sq puti cr
    sources
    0
end
