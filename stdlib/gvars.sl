import stdlib.sl

# A global's data label is made from its name the way the compiler makes a
# word's label: ASCII letters, digits and `_` stay, every other byte of the
# name's UTF-8 becomes `_` and two hex digits, and a leading digit gets a `_`
# in front; `_global` follows. So `counter` is `counter_global` and
# `line-no` is `line_2dno_global`, a valid label for any word name.

# `_` and the byte as two lowercase hex digits.
#gvars-hex [* | byte] -> [* | text]
word gvars-hex
    "0 1 2 3 4 5 6 7 8 9 a b c d e f" " " string-split swap   # digits byte
    2dup 16 / list-get "_" swap string-append       # digits byte "_h"
    -rot 16 % list-get string-append
end
compile-only

# The escapes of the code point's UTF-8 bytes.
#gvars-escape [* | codepoint] -> [* | text]
word gvars-escape
    dup 0x80 < if
        gvars-hex
    elif dup 0x800 < if
        dup 64 / 0xc0 + gvars-hex
        swap 64 % 0x80 + gvars-hex string-append
    elif dup 0x10000 < if
        dup 4096 / 0xe0 + gvars-hex
        over 64 / 64 % 0x80 + gvars-hex string-append
        swap 64 % 0x80 + gvars-hex string-append
    else
        dup 262144 / 0xf0 + gvars-hex
        over 4096 / 64 % 0x80 + gvars-hex string-append
        over 64 / 64 % 0x80 + gvars-hex string-append
        swap 64 % 0x80 + gvars-hex string-append
    end
end
compile-only

#gvars-digit? [* | codepoint] -> [* | flag]
word gvars-digit?
    dup '0' >= swap '9' <= and
end
compile-only

# An ASCII letter, digit or `_`: kept as it is in a label.
#gvars-label-char? [* | codepoint] -> [* | flag]
word gvars-label-char?
    dup gvars-digit?
    over 'a' >= 2 pick 'z' <= and or
    over 'A' >= 2 pick 'Z' <= and or
    swap '_' == or
end
compile-only

# The data label of the global named name.
#gvars-label [* | name] -> [* | label]
word gvars-label
    "" source-cursor-new ""                          # cursor out
    over source-cursor-peek gvars-digit? if "_" string-append end
    while over source-cursor-eof? not do
        swap source-cursor-read                      # out cursor codepoint
        dup gvars-label-char? if
            drop dup dup source-cursor-pos dup 1 - swap source-cursor-slice
        else
            gvars-escape
        end                                          # out cursor piece
        rot swap string-append                       # cursor out
    end
    nip "_global" string-append
end
compile-only

#gvars-def [*, nameTok, labelTok, suffix, before | after] -> [*, nameTok, labelTok | def]
# `:asm <name><suffix> { <before><label><after>`: a definition's text,
# its `:asm` and name tokens made from the user's name token, so the
# definition is located at the user's declaration.
word gvars-def
    >r >r                                   # nameTok labelTok suffix
    2 pick dup token-lexeme rot string-append token-with-lexeme   # nameTok labelTok defTok
    2 pick ":asm" token-with-lexeme         # nameTok labelTok defTok asmTok
    list-new swap list-append swap list-append list>syntax   # nameTok labelTok head
    r> syntax-concat
    over list-new swap list-append list>syntax syntax-concat
    r> syntax-concat
end
compile-only

#gvars-accessor [*, nameTok | label] -> [*]
# Emits the global's words: <name> pushes its address, <name>! stores the
# top of the stack in it and <name>+! adds the top of the stack to it.
word gvars-accessor
    over swap token-with-lexeme             # nameTok labelTok
    "" `{ lea rax, [rel` `] sub r12, 8 mov [r12], rax } ;` gvars-def -rot
    "!" `{ mov rax, [r12] add r12, 8 mov [rel` `], rax } ;` gvars-def -rot
    "+!" `{ mov rax, [r12] add r12, 8 add [rel` `], rax } ;` gvars-def
    nip nip syntax-concat syntax-concat emit
end
compile-only

# global <name>: an 8-byte zeroed variable; <name> pushes its address,
# <name>! ([* | v] -> [*]) stores v in it and <name>+! ([* | n] -> [*])
# adds n to it.  <name>@ ([*] -> [* | v]) is its value: the compiler makes it
# when it is used, as `<name> @`.  Its address, as a sized_global's, is a multiple of 8,
# whatever stands before it in the data: a locked instruction and a futex
# (threads.sl's mutexes, core.sl's _tls_lock) need that of a cell.
#global [*] -> [*]
word global
    ct-parser-consume                       # nameTok
    dup token-lexeme gvars-label            # nameTok label
    "align 8\n" over string-append ": dq 0" string-append ct-output-append-data
    gvars-accessor
end
immediate
compile-only

# sized_global <name> <bytes>: a zeroed variable of <bytes> bytes, with
# the words of a global (<name>@, <name>! and <name>+! its first 8 bytes').
#sized_global [*] -> [*]
word sized_global
    ct-parser-consume                       # nameTok
    dup token-lexeme gvars-label            # nameTok label
    ct-parser-eof? if "sized_global needs a size" ct-parser-error end
    ct-parser-consume token-lexeme          # nameTok label size
    dup try-string>int not if drop "sized_global needs a size, a number of bytes" ct-parser-error end
    nip dup 0 < if drop "sized_global's size is below 0" ct-parser-error end
    int>string
    "align 8\n" 2 pick string-append ": times " string-append swap string-append " db 0" string-append
    ct-output-append-data
    gvars-accessor
end
immediate
compile-only
