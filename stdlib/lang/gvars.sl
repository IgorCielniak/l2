import ../stdlib.sl

# A global's data label is made from its name the way the compiler makes a
# word's label: ASCII letters, digits and `_` stay, every other byte of the
# name's UTF-8 becomes `_` and two hex digits, and a leading digit gets a `_`
# in front; `_global` follows. So `counter` is `counter_global` and
# `line-no` is `line_2dno_global`, a valid label for any word name.

# `_` and the byte as two lowercase hex digits.
[* | byte:any] -> [* | text:any]
word gvars-hex
    "0 1 2 3 4 5 6 7 8 9 a b c d e f" " " string-split swap   # digits byte
    2dup 16 / list-get "_" swap string-append       # digits byte "_h"
    -rot 16 % list-get string-append
end
compile-only

# The escapes of the code point's UTF-8 bytes.
[* | codepoint:any] -> [* | text:any]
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

[* | codepoint:any] -> [* | bool]
word gvars-digit?
    dup '0' >= swap '9' <= and
end
compile-only

# An ASCII letter, digit or `_`: kept as it is in a label.
[* | codepoint:any] -> [* | bool]
word gvars-label-char?
    dup 'a' >= if 'z' <= ret end
    dup gvars-digit? if drop 1 ret end
    dup 'A' >= over 'Z' <= and swap '_' == or
end
compile-only

# The data label of the global named name.
[* | name:any] -> [* | label:any]
word gvars-label
    "" source-cursor-new dup source-cursor-peek gvars-digit? if "_" else "" end 0
    let c out from in                       # from: where the characters kept begin
        while c source-cursor-eof? not do
            c source-cursor-read nip
            let cp in
                cp gvars-label-char? if continue end
                c source-cursor-pos
                let to in
                    out c from to 1 - source-cursor-slice string-append
                    cp '-' == if "_2d" else cp gvars-escape end string-append out!
                    to from!
                end
            end
        end
        out c from c source-cursor-pos source-cursor-slice string-append "_global" string-append
    end
end
compile-only

# Emits the global's words: <name> pushes its address, <name>! stores the
# top of the stack in it and <name>+! adds the top of the stack to it.  Their
# `:asm` and names are made from the user's name token, so each definition is
# located at the user's declaration.
[*, nameTok:any | label:any] -> [*]
word gvars-accessor
    over swap token-with-lexeme over ":asm" token-with-lexeme
    let name label asm in
        name token-lexeme let n in
            `$( asm ) $( name ) { lea rax, [rel $( label ) ] sub r12, 8 mov [r12], rax } ;
            $( asm ) $( name n "!" string-append token-with-lexeme ) { mov rax, [r12] add r12, 8 mov [rel $( label ) ], rax } ;
            $( asm ) $( name n "+!" string-append token-with-lexeme ) { mov rax, [r12] add r12, 8 add [rel $( label ) ], rax } ;` emit
        end
    end
end
compile-only

# global <name>: an 8-byte zeroed variable; <name> pushes its address,
# <name>! ([* | v:any] -> [*]) stores v in it and <name>+! ([* | n:int] -> [*])
# adds n to it.  <name>@ ([*] -> [* | v:any]) is its value and <name>-!
# ([* | n:int] -> [*]) subtracts n from it: the compiler makes these two when they
# are used, as `<name> @` and `neg <name>+!`.  Its address, as a sized_global's, is a multiple of 8,
# whatever stands before it in the data: a locked instruction and a futex
# (threads.sl's mutexes, core.sl's _tls_lock) need that of a cell.
[*] -> [*]
word global
    ct-parser-consume                       # nameTok
    dup token-lexeme gvars-label            # nameTok label
    "align 8\n" over string-append ": dq 0" string-append ct-output-append-data
    gvars-accessor
end
immediate
compile-only

# sized_global <name> <bytes>: a zeroed variable of <bytes> bytes, with
# the words of a global (<name>@, <name>!, <name>+! and <name>-! its first 8 bytes').
[*] -> [*]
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
