# The built-in modifiers written with ct-modifier-define, as control.sl
# writes if and the loops: inline, preserve, priority, noinline, noreturn,
# returns-twice, must-use, pure, wrapping, immediate, compile-only,
# runtime-only and runtime.  After
# an import of it, those names are these modifiers; the code built and the
# messages are the native ones' (the compiler's own stay the default).
#
#   import modifiers_builtin.sl
#
# It imports nothing, and is imported by nothing in the stdlib: a program
# opts in.

#_mbi-next? [*, a | b] -> [* | flag]
# The next token is A or B (the input's end is neither).
word _mbi-next?
    0 ct-parser-peek
    dup nil? if drop drop drop 0 ret end
    token-lexeme
    rot over string-equal? if drop drop 1 ret end
    string-equal?
end
compile-only

#_mbi-inline [* | h] -> [*]
# inline word, inline :asm, inline preserve: copied into every caller.
word _mbi-inline
    "word" ":asm" _mbi-next? if else
        "preserve" "preserve" _mbi-next? if else
            drop "[definition-modifier-invalid] 'inline' must be followed by 'word', ':asm', or 'preserve'" ct-modifier-error
        end
    end
    "inline" 1 ct-def-set-flag
end
compile-only

#_mbi-preserve [* | h] -> [*]
# preserve word, preserve :asm: kept when nothing calls it.
word _mbi-preserve
    "word" ":asm" _mbi-next? if else
        drop "[definition-modifier-invalid] 'preserve' must be followed by 'word' or ':asm'" ct-modifier-error
    end
    "preserve" 1 ct-def-set-flag
end
compile-only

#_mbi-priority [* | h] -> [*]
# priority N: the next definition's priority.
word _mbi-priority
    ct-parser-consume
    dup token-lexeme try-string>int if swap drop ct-def-set-priority ret end
    drop
    "[parser-priority-invalid] invalid priority '" over token-lexeme string-append "' at " string-append
    over token-line int>string string-append ":" string-append
    swap token-column int>string string-append
    ct-modifier-error
end
compile-only

#_mbi-flag [* | h] -> [*]
# A suffix modifier: the flag of its name set.
word _mbi-flag
    ct-modifier-name dup "runtime" string-equal? if drop "runtime-only" end
    1 ct-def-set-flag
end
compile-only

#_mbi-defs [*] -> [*]
word _mbi-defs
    "inline" "_mbi-inline" "prefix" nil ct-modifier-define
    "preserve" "_mbi-preserve" "prefix" nil ct-modifier-define
    "priority" "_mbi-priority" "prefix" nil ct-modifier-define
    "noinline" "_mbi-flag" "suffix" nil ct-modifier-define
    "noreturn" "_mbi-flag" "suffix" nil ct-modifier-define
    "returns-twice" "_mbi-flag" "suffix" nil ct-modifier-define
    "must-use" "_mbi-flag" "suffix" nil ct-modifier-define
    "pure" "_mbi-flag" "suffix" nil ct-modifier-define
    "wrapping" "_mbi-flag" "suffix" nil ct-modifier-define
    "immediate" "_mbi-flag" "suffix" nil ct-modifier-define
    "compile-only" "_mbi-flag" "suffix" nil ct-modifier-define
    "runtime-only" "_mbi-flag" "suffix" nil ct-modifier-define
    "runtime" "_mbi-flag" "suffix" nil ct-modifier-define
end
compile-only
compile-time _mbi-defs
