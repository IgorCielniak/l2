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
    # (most are a name of letters, digits and _, with a - here and there)
    dup "-" "_" string-replace identifier? over string-length 2 pick string-utf8-length == and if "-" "_2d" string-replace "_global" string-append ret end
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

# The type after the colon of `NAME:TYPE` (the tokens after its first, `List`, `(`,
# `Point`, `)`, are read here), and the token of NAME alone; "" for none: a private
# name has a colon too, after its file.
[* | nameTok:any] -> [*, nameTok:any | type:any]
word gvars-typed-name
    dup token-lexeme ":" string-split let tok parts in
        parts 0 list-get ".sl" string-ends-with? if 2 else 1 end let n in
            parts list-length n == if tok "" ret end
            tok parts 0 n list-slice ":" string-join token-with-lexeme
            parts n parts list-length list-slice ":" string-join
        end
    end
    dup "" string-equal? if "write the type right after the colon: `global NAME:TYPE`" ct-parser-error end
    # (`List(Point)`, `ptr(int -> int)`)
    ct-parser-eof? if 0 else 0 ct-parser-peek token-lexeme "(" string-equal? end if
        0 let ty depth in
            begin
                ct-parser-eof? if "a global's type has no `)`" ct-parser-error end
                ct-parser-consume token-lexeme let t in
                    t "(" string-equal? if 1 depth+! end
                    t ")" string-equal? if -1 depth+! end
                    # (no blank before a `(`, nor before a `)` but one after an arrow: `List(ptr(int -> ))`)
                    ty t "(" string-equal? t ")" string-equal? ty "->" string-ends-with? not and or ty "(" string-ends-with? or if "" else " " end
                    string-append t string-append ty!
                end
                depth 0 == if break end
            again
            # (`|0`: or 0)
            ct-parser-eof? if 0 else 0 ct-parser-peek token-lexeme "|0" string-equal? end if
                ct-parser-consume drop ty "|0" string-append ty!
            end
            ty
        end
    end
    # (a global is one cell)
    dup gvars-cells? if
        "a global holds one cell, and a `" swap string-append "` is two or more: use one for each, or a struct" string-append ct-parser-error
    end
end
compile-only

# Whether a value of the type is more than one cell: a str, or a kind made of some.
[* | type:any] -> [* | bool]
word gvars-cells?
    dup "str" string-equal? if drop 1 ret end
    ct-kind-info dup nil? if drop 0 ret end
    "form" map-get if "tuple" string-equal? else drop 0 end
end
compile-only

# Emits the global's words: <name> pushes its address, <name>! stores the
# top of the stack in it and <name>+! adds the top of the stack to it.  Their
# `:asm` and names are made from the user's name token, so each definition is
# located at the user's declaration.  The address has its effect, and each where the global has a
# type: the compiler takes <name>@'s from <name>!.
[*, nameTok:any, type:any | label:any] -> [*]
word gvars-accessor
    2 pick ":asm" token-with-lexeme
    let name ty label asm in
        name token-lexeme let n in
            ty "" string-equal? if
                `[*] -> [* | addr:ptr] $( asm ) $( name ) { lea rax, [rel $( label ) ] sub r12, 8 mov [r12], rax } ;
                $( asm ) $( name n "!" string-append token-with-lexeme ) { mov rax, [r12] add r12, 8 mov [rel $( label ) ], rax } ;
                $( asm ) $( name n "+!" string-append token-with-lexeme ) { mov rax, [r12] add r12, 8 add [rel $( label ) ], rax } ;` emit
            else
                `[*] -> [* | addr:ptr] $( asm ) $( name ) { lea rax, [rel $( label ) ] sub r12, 8 mov [r12], rax } ;
                [* | $( name "value:" ty string-append token-with-lexeme )] -> [*]
                $( asm ) $( name n "!" string-append token-with-lexeme ) { mov rax, [r12] add r12, 8 mov [rel $( label ) ], rax } ;
                [* | n:int] -> [*]
                $( asm ) $( name n "+!" string-append token-with-lexeme ) { mov rax, [r12] add r12, 8 add [rel $( label ) ], rax } ;` emit
            end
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
#
# global <name>:<type>: the same for values of that type, as in an effect: <name>@ gives
# one, and <name>! takes one (`global here:Point`, `global jobs:List(Job)`).
[*] -> [*]
word global
    ct-parser-consume                       # nameTok
    dup token-lexeme ":" string-contains? if gvars-typed-name else "" end
    over token-lexeme gvars-label           # nameTok type label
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
    dup token-lexeme ":" string-contains? if gvars-typed-name else "" end       # nameTok type
    dup "" string-equal? not if "a sized_global has no type: it is BYTES bytes, of anything" ct-parser-error end
    over token-lexeme gvars-label           # nameTok type label
    ct-parser-eof? if "sized_global needs a size" ct-parser-error end
    ct-parser-consume token-lexeme          # nameTok type label size
    dup try-string>int not if drop "sized_global needs a size, a number of bytes" ct-parser-error end
    nip dup 0 < if drop "sized_global's size is below 0" ct-parser-error end
    int>string
    "align 8\n" 2 pick string-append ": times " string-append swap string-append " db 0" string-append
    ct-output-append-data
    gvars-accessor
end
immediate
compile-only
