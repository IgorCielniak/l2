# Of l2s.sl, the compiler, which imports this file in its place: --repl.

import live_client.sl only live_send

# ---- --repl: an interactive prompt on compile-time code --------------------

# ---- The records of the parts below

# --repl's session (rp).
struct ReplSession
    field imports CtList*     # its import lines, the files loaded and the
    field loads CtList*       # definitions typed (strings)
    field defs CtList*
    field editor StrRec*
    field colors int        # its output has colours
    field line ptr          # the line editor
    field dir ptr           # the temp directory, and in it the session's source
    field path ptr          # file (C strings)
    field autostack int     # the stack is shown after each line
    field pid int           # the program the definitions go to (:attach; 0: none)
    field note StrRec*      # comment lines just typed, for the definition after them (0: none)
end

# What a process of the session leaves to the one that goes on at a mark, or
# starts the session again (rp-back; shared, 0: no mark was made yet).
struct ReplBack
    field act int           # 0 nothing, 1 the session goes on at the mark, 2 it starts again
    field level int         # the mark's, from 1
    field defs int          # how many definitions, imports and files are forgotten,
    field imports int
    field loads int
    field sent int          # and texts that went to running programs, which stay
    field autostack int     # the settings, which stay: ReplSession's
    field pid int
    field editor_len int    # then the texts' lengths: the editor, for 2 the variable
    field var_len int       # and its value (rp-restart), the lines typed since the mark
    field value_len int     # (each with a newline)
    field lines_len int
end

# A mark (:mark), known to the processes made after it; the one that made it
# waits there, with the session as it was.
struct ReplMark
    field prev ReplMark*    # the one before it (0: none)
    field level int
    field name StrRec*
    field defs int          # the session's counts then: rp-defs-n and the others,
    field imports int
    field loads int
    field sent int
    field lines int         # and the history's lines
end

# An extern's declaration, read by the REPL (rp-extern).
struct ExternLine
    field kind int          # 0 not one, 1 a C declaration, 2 counts
    field result ptr        # 1: the result's type and the parameters
    field result_len int
    field params ptr
    field params_len int
    field ins int           # 2: the counts
    field outs int
end

# A label or a goto of the definition being read (labs).
struct GotoLabel
    field goto int
    field name ptr
    field name_len int
    field line int
end

# An import's `only` names (ns-onames).
struct OnlyNames
    field line int          # the import's
    field target ptr        # its target as it is written
    field target_len int
    field alias ptr
    field alias_len int
    field path ptr          # the file
    field path_len int
    field room int          # the names there is room for
    field names Text*       # (ns-on of them)
end

# A modifier (md-tab).
struct Modifier
    field name StrRec*
    field handler StrRec*
    field places int        # 1 before the definition, 2 after it, 3 both
    field kinds int         # the definitions it takes: 0 any, 1 a word, 2 an :asm word
    # one modifier-word made (no handler):
    field sets int          # the definition's flags it sets
    field number int        # a number is read after it: the priority
    field nexts int 4       # the words one of which follows it (StrRec), how many
    field nnexts int
end

# A modifier at its place in the text: one before a definition not read yet
# (md-pend), or the one whose handler runs (md-ctx).
struct ModUse
    field modifier Modifier*
    field tok ptr
    field len int
    field line int
    field file File*
    field place int         # 0 none runs, 1 before the definition, 2 after it
end

# A change waiting for the definition (md-q).
struct ModChange
    field use int           # the modifier (its number in md-pend)
    field op int            # 0 a word of ct-modifier-later, else 1000 + the change (see md-apply)
    field value Value
    field value2 Value
end

# A tag of a definition (md-tags).
struct ModTag
    field entry Entry*
    field tag StrRec*
    field value Value
end

# A body a modifier gave a definition (md-bodies).
struct ModBody
    field entry Entry*
    field text StrRec*
end

# A definition whose new body is read next (md-redef).
struct ModRedef
    field entry Entry*
    field start int         # the body's place in ct-pend
    field end int
end

# An :asm definition's name token (asm-nt).
struct AsmName
    field name ptr
    field name_len int
    field line int
end

# Where the text of a body a modifier gave starts in what is read next
# (bd-pend).
struct BodyStart
    field text StrRec*
    field at int
end

# A definition the preview shows, in the order of the forms (pv-fm).
struct ShownDef
    field entry Entry*
    field kind int          # 1 an :asm word, above 1 the text of a compile-time
                            # body's ops, else a word
end

# A part of a text.
struct Span
    field at ptr
    field end ptr
end

# The state of the reader after an import (see import-resume).
struct ReaderPlace
    field cur ptr
    field end ptr
    field line int
    field file File*
    field depth int         # its mdepth and mfloor
    field floor int
end

# A definition whose reading another interrupted (rc-stk): the ops made.
struct OpenCode
    field ops CodeOp*
    field count int
    field cap int
    field entry Entry*
    field places ptr        # its ops' places in the source (rc-ln)
end

# A value the stack cache holds (see Stack cache).
struct CacheValue
    field tag int
    field x int
end

# The stack cache's tables (sc-m), those of 10 by register.
struct CacheTables
    field values CacheValue 64
    field held int 64       # the registers held
    field cells int 10      # the stack cell a register holds unchanged
    field slots int 10      # the frame slot ([rbp - slot]) it holds unchanged,
                            # or 0
    field stored int 10     # a flush's cells stored
    field picked CacheValue 4   # a shuffle's operands
end

# A rule of the pairs of ops (rc-rules, rc-lrules): two words, or a literal
# and a word, by the numbers of their names.
struct PairRule
    field first int         # the word, or the literal's value
    field second int
    field out1 int          # what they become (0: nothing)
    field out2 int
    field whole int         # (a rule of two words) it has a replacement
    field off int           # it is turned off
end

# A label of a copy: the one it stands for, and it.
struct LabelPair
    field from int
    field to int
end

# The labels of a word's copy (see qs-label), after their count.
struct LabelMap
    field count int
end

# A label jumped to, and the frames open there.
struct LabelFrames
    field label int
    field frames int
end

# A word's copy for a quotation (see qs-copy).
struct QuotCopy
    field copy Entry*
    field of Entry*         # the word it is a copy of
    field name ptr          # the quotation's word
    field name_len int
    field addr int          # given its address, which it runs with `call`
end

# The copies made.
struct QuotCopies
    field count int
    field copies QuotCopy 256
end

# Ranges of the two texts a diff still compares (see vb-blocks).
struct DiffRange
    field alo int
    field ahi int
    field blo int
    field bhi int
end

# Lines the two texts have in common.
struct DiffBlock
    field a int
    field b int
    field count int
end

# A step of a diff: lines a1 to a2 of the first are b1 to b2 of the second.
struct DiffCode
    field tag int           # 1 the same lines
    field a1 int
    field a2 int
    field b1 int
    field b2 int
end

# Rewrites the asm post-opt made in a region (ao-vlog).
struct AsmRewrites
    field block int         # its DCE block (from 1)
    field round int         # the round and pass, -1 as it is written back, -2
                            # count is its rounds
    field kind int
    field count int
end

# A block of the code a definition made (dce-blk).
struct CodeBlock
    field entry Entry*
    field start int
    field end int
    field gone int          # the bytes dropped before it
end

# A label and the word it is of (dce-ht).
struct LabelOwner
    field name ptr
    field name_len int
    field entry Entry*
end

# A label's line in the region read (ao-labs).
struct AsmLabel
    field name ptr
    field name_len int
    field line int
end

# A label that maps to another (see ao-alias).
struct AsmAlias
    field name ptr
    field name_len int
    field to ptr
    field to_len int
end

# A cell of the data stack the pass follows (ao-cells).
struct AsmCell
    field cell int
    field count int         # the registers that hold it
    field regs u8 16        # (rule G: the line of the last store to it, a cell)
end

# What memory an operand names (see ao-mem-kind).
struct AsmMem
    field cell int
    field kind int          # 0 none, 1 not a cell of the data stack, 2 a cell
end

# What a line of the code is (ao-line-rec), its text before it.
struct AsmLine
    field class int         # 1 a label alone, 2 an instruction, 3 other code, 4
                            # blank or a comment
    field len int           # the mnemonic's length and it, in lower case
    field mnem u8 32
    field facts int         # (see ao-facts)
    field fam0 int          # the first operand's register, and 64-bit register
    field g0 int
    field g1 int            # the second's 64-bit register
    field mems AsmMem 2     # the memory the two name
    field imm1 int          # the second's value
    field more int          # of an instruction 1 when it goes (A), 2 when an
                            # operand may name a definition's own label; 1 for a
                            # line with nothing on it
    field text ptr          # the line
    field text_len int
    field nops int          # its operands (as many as there are; of a label its name)
    field ops Text 8
end

# Text to stdout.
[*, a:ptr | n:int] -> [*]
word out-text
    let a n in 1 a n write-all end
end

# Source text compiled as a file of that name.
[*, a:ptr, n:int, name-a:ptr | name-n:int] -> [*]
word compile-text
    let a n na nn in
        nfiles @ files entry
        dup na File.path! dup nn File.path_len! dup 0 File.dev! dup pg-file-rec @ as int File.ino! dup 0 File.alias! dup 0 File.alias_len!
        nfiles nfiles @ 1 + !
        # (a 0 before it: a column is counted from its own line's start, not
        # from the text before it, as a file's)
        src-free @ 0 u8! src-free src-free @ 1 + !
        src-free @
        let rec:File start in
            a start n copy-bytes
            src-free src-free @ n + !
            src-free @ rec.end!
            start rec.start!
            cur @ src-end @ lineno @ file @ mfloor @
            let oc oe ol of omf in
                file rec !
                alias-len @
                let oal in
                    alias-len 0 !
                    start src-free @ raw-texts ns-rename-file
                    drop start!
                    alias-len oal !
                end
                src-free @ rec.end!
                start rec.start!
                cur start ! src-end src-free @ ! lineno 1 ! file rec ! mfloor mdepth @ !
                start ow-forget
                rec start compile-source-nested
                cur oc ! src-end oe ! lineno ol ! file of ! mfloor omf !
                pl-base
            end
        end
        dg-errs @ 0 > if dg-finish end
    end
end

# The word opens a definition or a block (depth up one) or ends one
# (down one).
[*, ta:ptr, tn:int | depth:int] -> [* | depth:int]
word repl-depth-word
    let ta tn depth in
        ta tn "word" s= ta tn "{" s= or if depth 1 + ret end
        ta tn role-of match
            [ROLE_CHAINIF] => depth 1 + ret
            # (a library's: foreach; not one that makes a definition: repl-form?)
            [ROLE_OPENS] => ta tn form-of nip 0 == if depth 1 + ret end
            [ROLE_CLOSES | ROLE_CHAIN] => depth 1 - ret
            [_] =>
        end
        ta tn "}" s=
        if depth 1 - else depth end
    end
end

# The word starts its line, its place i, and defines a block word or a modifier: where
# that ends, its `;` (n: it goes on; -1: it is no such definition).
[*, text:ptr, n:int, i:int | len:int] -> [* | end:int]
word repl-block-def
    let a n i m in
        a i + m "block-word" s= a i + m "modifier-word" s= or not if -1 ret end
        i while dup 0 > and-if dup 1 - a + u8@ '\n' != end do
            1 - dup a + u8@ is? [' ' | '\t'] not if drop -1 ret end
        end drop
        i m + while dup n < and-if dup a + u8@ ';' != end do
            dup a + u8@ '#' == if while dup n < and-if dup a + u8@ '\n' != end do 1 + end else 1 + end
        end
    end
end

# The word starts its line and a form that goes on to an end: a static-assert
# (after a condition it is the built-in), or a struct, enum or template with
# its name after it.
[*, text:ptr, end:ptr, a:ptr | n:int] -> [* | bool]
word repl-form?
    let t e a n in
        a n "static-assert" s= not if
            a n "struct" s= a n "cstruct" s= or a n "cunion" s= or a n "enum" s= or
            a n "bits" s= or a n "variant" s= or a n "template" s= or a n "private" s= or
            a n bo-find 0 >= if a n form-of nip 0 != or end not if 0 ret end
            a n + e < and-if a n + u8@ is? [' ' | '\t'] a n "private" s= or end not if 0 ret end
        end
        while a t > and-if a 1 - u8@ '\n' != end do
            -1 a+!
            a u8@ ' ' == a u8@ '\t' == or not if 0 ret end
        end
        1
    end
end

# The definitions and blocks the text leaves open.
[*, a:ptr | n:int] -> [* | depth:int]
word repl-depth
    0 0 0
    let a n depth ts i in
        while i n <= do
            i n < if a i + u8@ else 0 end
            let c in
                # (as the tokenizer reads it: a quote or a # ends the word
                # before it; a string or a character literal runs to its
                # unescaped closing quote, a comment to the line's end)
                c is? [0 | ' ' | '\n' | '\t' | '\r' | '"' | '\'' | '#'] if
                    i ts > if
                        a n ts i ts - repl-block-def let to in
                            to 0 >= if
                                to n >= if depth 1 + ret end
                                to i! to 1 + ts! 1 i+! continue
                            end
                        end
                        a ts + i ts - depth repl-depth-word depth!
                    end
                    a a n + a ts + i ts - repl-form? if 1 depth+! end
                    c is? ['"' | '\''] if
                        1 i+!
                        while i n < and-if a i + u8@ c != end do
                            a i + u8@ '\\' == i 1 + n < and if 1 i+! end
                            1 i+!
                        end
                    end
                    c '#' == if
                        while i n < and-if a i + u8@ '\n' != end do 1 i+! end
                    end
                    i 1 + ts!
                end
            end
            1 i+!
        end
        depth
    end
end

# The line defines the
# name with the keyword (a space, a tab, a carriage return or the line's
# end after it).
[*, line-a:ptr, line-n:int, key-a:ptr, key-n:int, name-a:ptr | name-n:int] -> [* | bool]
word def-line?
    let la ll ka kn wa wn in
        ll kn wn + < if 0 ret end
        la kn ka kn s= not if 0 ret end
        la kn + wn wa wn s= not if 0 ret end
        ll kn wn + == if 1 ret end
        la kn wn + + u8@ is? [' ' | '\t' | '\r']
    end
end

# The line defines the name: its word, inline word, :asm, inline
# :asm, macro, const or variable line, at its start, or its extern line
# (extern NAME ..., extern RET NAME(...) or extern RET (*NAME)(...)).
[*, line-a:ptr, line-n:int, name-a:ptr | name-n:int] -> [* | bool]
word line-defines?
    let la ll wa wn in
        la ll "inline word " wa wn def-line? if 1 ret end
        la ll "word " wa wn def-line? if 1 ret end
        la ll ":asm " wa wn def-line? if 1 ret end
        la ll "inline :asm " wa wn def-line? if 1 ret end
        la ll "macro " wa wn def-line? if 1 ret end
        la ll "const " wa wn def-line? if 1 ret end
        la ll "variable " wa wn def-line? if 1 ret end
        la ll "extern " wa wn def-line? if 1 ret end
        ll 7 > and-if la 7 "extern " s= end if
            7
            let i in
                while i wn + ll < do
                    la i + 1 - u8@ is? [' ' | '*']
                    and-if la i + wn wa wn s= end
                    # (NAME(, or a function pointer's *NAME)( )
                    and-if la i + wn + ll i - wn - dup 0 > if 2dup "(" starts_with? -rot ")(" starts_with? or else 2drop 0 end end
                    if 1 ret end
                    1 i+!
                end
            end
        end
        0
    end
end

# Where the stdlib defines the word (line-defines?; 0 0:
# nowhere).
[*, name-a:ptr | name-n:int] -> [*, path:ptr | line:int]
word repl-find
    0 0
    let wa wn rp rl in
        1 incs entry dup Text.at@ swap Text.len@
        list-make
        let da dn files:CtList in
            dn ct-alloc
            let p in
                da p dn 1 - copy-bytes
                p dn + 1 - 0 u8!
                p files sl-files
            end
            files sort-strings
            files.count@ for
                rp 0 == if
                    files files.count@ r@ - list-text drop
                    let path in
                        path file-read 0 0
                        let ta tn i ln in
                            while i tn < rp 0 == and do
                                i
                                while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                                let e in
                                    1 ln+!
                                    ta i + e i - wa wn line-defines? if path rp! ln rl! end
                                    e 1 + i!
                                end
                            end
                        end
                    end
                end
            end
        end
        rp rl
    end
end

# ---- --repl: the session ---------------------------------------------------
#
# The session's record is rp's ReplSession.

# A colour's code to stdout when the colours are on.
[*, code:ptr | n:int] -> [*]
word rp-c
    rp @ ReplSession.colors@ if out-text else 2drop end
end

# A line in a colour.
[*, code:ptr, n:int, text:ptr | tn:int] -> [*]
word rp-say
    let ca cn ta tn in
        ca cn rp-c ta tn out-text "\e[0m" rp-c "\n" out-text
    end
end

# A colour's code to the text builder when the colours are on.
[*, code:ptr | n:int] -> [*]
word tb-rp-c
    rp @ ReplSession.colors@ if tb-append else 2drop end
end

# The cell as an unsigned number.
[* | n:int] -> [*]
word tb-rp-udec
    dup 0 < if
        dup 1 shr 5 /
        let n q in
            q tb-rp-udec
            n q 10 * - '0' + tb-byte
        end
        ret
    end
    tb-udec
end

# The cell in hex (unsigned).
[* | n:int] -> [*]
word tb-rp-uhex
    dup 4 shr dup if tb-rp-uhex else drop end
    15 band hex_char tb-byte
end

# A string added to the list.
[*, list:CtList, a:ptr | n:int] -> [*]
word rp-push
    ct-str 1 swap list-push
end

# The session's source: its imports, the files loaded and the definitions
# typed.
[*] -> [*, a:ptr | n:int]
word rp-source
    ct-tb-n @ 1
    let s first in
        3 for
            rp @ 3 r@ - 8 * + @
            let l in
                l @ for
                    first not if '\n' tb-byte end
                    0 first!
                    l l @ r@ - list-text tb-append
                end
            end
        end
        '\n' tb-byte
        s tb-take str-text
    end
end

# The text's first token (after the effect above a word).
[*, a:ptr | n:int] -> [*, a:ptr | n:int]
word rp-first-token
    rp-past-effect
    let a n in
        0
        while dup n < and-if a over + u8@ is? [' ' | '\t' | '\r' | '\n'] end do 1 + end
        dup
        while dup n < and-if a over + u8@ is? [' ' | '\t' | '\r' | '\n'] not end do 1 + end
        over - swap a + swap
    end
end

# The token starts a definition (the input is kept in the session).
[*, a:ptr | n:int] -> [* | bool]
word rp-def-keyword?
    let a n in
        a n "word" s= a n "inline" s= or a n ":asm" s= or a n ":py" s= or
        a n "macro" s= or a n "const" s= or a n "extern" s= or a n "struct" s= or
        a n "cstruct" s= or a n "cunion" s= or a n "variable" s= or a n "flags" s= or
        a n "callback" s= or a n "global" s= or a n "sized_global" s= or a n "enum" s= or
        a n "variant" s= or a n "bits" s= or a n "type" s= or a n "derive" s= or a n "priority" s= or
    end
end

# A line of the text starts the definition of main.
[*, a:ptr | n:int] -> [* | bool]
word rp-defines-main?
    0
    let a n i in
        while i n < do
            i
            while dup n < and-if a over + u8@ '\n' != end do 1 + end
            let e in
                i
                while dup e < and-if a over + u8@ is? [' ' | '\t'] end do 1 + end
                let t in
                    3 for
                        "inline word " r@ 1 == if 2drop "word " end r@ 2 == if 2drop ":asm " end
                        let ka kn in
                            e t - kn > and-if a t + kn ka kn s= end if
                                t kn +
                                while dup e < and-if a over + u8@ is? [' ' | '\t'] end do 1 + end
                                let m in
                                    e m - 4 >= and-if a m + 4 "main" s= end if
                                        e m - 4 == if 1 ret end
                                        a m + 4 + u8@ is? [' ' | '\t' | '\r'] if 1 ret end
                                    end
                                end
                            end
                        end
                    end
                end
                e 1 + i!
            end
        end
        0
    end
end

# The text's last line that defines the name (line-defines?); 0: none.
[*, text-a:ptr, text-n:int, name-a:ptr | name-n:int] -> [* | line:int]
word rp-def-line
    0 0 0
    let ta tn wa wn i ln found in
        while i tn < do
            i
            while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
            let e in
                1 ln+!
                ta i + e i - wa wn line-defines? if ln found! end
                e 1 + i!
            end
        end
        found
    end
end

# Where the word is defined: the text and its line there; the session
# first (the newest definition), then the stdlib (0 0 0: nowhere).
[*, name-a:ptr | name-n:int] -> [*, text-a:ptr, text-n:int | line:int]
word rp-locate
    let wa wn in
        2 for
            rp @ r@ 1 == if 8 else 16 end + @
            let l in
                l @ for
                    l r@ 1 - list-text
                    let ta tn in
                        ta tn wa wn rp-def-line
                        dup if ta tn rot ret end
                        drop
                    end
                end
            end
        end
        wa wn repl-find
        let path line in
            path 0 == if 0 0 0 ret end
            path file-read line
        end
    end
end

# Line k (from 1) of the text, without its end (n -1: past the end).
[*, text-a:ptr, text-n:int | k:int] -> [*, a:ptr | n:int]
word rp-text-line
    0
    let ta tn k i in
        k 1 - for
            while i tn < and-if ta i + u8@ '\n' != end do 1 i+! end
            i tn >= if ta -1 ret end
            1 i+!
        end
        i tn >= k 1 > and if ta -1 ret end
        i
        while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
        i -
        dup 0 > if ta i + over + 1 - u8@ '\r' == if 1 - end end
        ta i + swap
    end
end

# The comment lines above the definition, in order, their # and the
# spaces around them taken off.
[*, text-a:ptr, text-n:int | line:int] -> [* | list:CtList]
word rp-doc-lines
    list-make
    let ta tn dl out in
        dl
        let first in
            dl 1 - for
                ta tn r@ rp-text-line
                let la ll in
                    0
                    while dup ll < and-if la over + u8@ is? [' ' | '\t'] end do 1 + end
                    dup ll < and-if la over + u8@ '#' == end
                    nip not if break end
                end
                -1 first+!
            end
            dl first - for
                ta tn dl r@ - rp-text-line
                let la ll in
                    0
                    while dup ll < and-if la over + u8@ is? [' ' | '\t'] end do 1 + end
                    1 +
                    while dup ll < and-if la over + u8@ is? [' ' | '\t' | '\r' | '\n'] end do 1 + end
                    ll
                    let b e in
                        while e b > and-if la e + 1 - u8@ is? [' ' | '\t' | '\r'] end do -1 e+! end
                        out la b + e b - rp-push
                    end
                end
            end
        end
        out
    end
end

# The definition's lines: from its first to its end (a word), its }
# (:asm), its ; (a macro), or the first alone.
[*, text-a:ptr, text-n:int | line:int] -> [* | list:CtList]
word rp-def-source
    list-make
    let ta tn dl out in
        ta tn dl rp-text-line
        let sa sn in
            sn 0 < if out ret end
            sn 5 >= and-if sa 5 ":asm " s= end
            sn 6 >= and-if sa 6 "macro " s= end
            sn 5 >= and-if sa 5 "word " s= end sn 12 >= and-if sa 12 "inline word " s= end or
            ct-tb-n @
            let asm mac wrd s in
                500 for
                    ta tn dl 500 + r@ - rp-text-line
                    let la ll in
                        ll 0 < if break end
                        out la ll rp-push
                        la ll tb-append '\n' tb-byte
                        ll
                        while dup 0 > and-if la over + 1 - u8@ is? [' ' | '\t' | '\r'] end do 1 - end
                        let e in
                            wrd if ct-tb s + ct-tb-n @ s - repl-depth 0 <= if break end end
                            asm if la ll "}" has-text? if break end end
                            mac if e 0 > and-if la e + 1 - u8@ ';' == end if break end end
                            asm mac or wrd or not if break end
                        end
                    end
                end
                ct-tb-n s !
            end
        end
        out
    end
end

# Without the white space around it.
[*, a:ptr | n:int] -> [*, a:ptr | n:int]
word rp-trim
    let a n in
        while n 0 > and-if a u8@ is? [' ' | '\t' | '\r' | '\n'] end do 1 a+! -1 n+! end
        while n 0 > and-if a n + 1 - u8@ is? [' ' | '\t' | '\r' | '\n'] end do -1 n+! end
        a n
    end
end

# A decimal number (a - before it).
[*, a:ptr | n:int] -> [*, value:int | ok:bool]
word rp-parse-dec
    0 0
    let a n v neg in
        n 0 > and-if a u8@ '-' == end if 1 neg! 1 a+! -1 n+! end
        n 0 == if 0 0 ret end
        n for
            a n + r@ - u8@
            dup '0' < over '9' > or if drop 0 0 ret end
            '0' - v 10 * + v!
        end
        neg if 0 v - else v end 1
    end
end

# An extern's declaration (the line): `extern RET NAME(PARAMS)` or `extern NAME IN OUT`.
[*, text-a:ptr, text-n:int, line:int, name-a:ptr | name-n:int] -> [* | rec:ExternLine]
word rp-extern
    ExternLine.size ct-alloc
    let ta tn dl wa wn r:ExternLine in
        ta tn dl rp-text-line
        let la ll in
            ll 7 < if r ret end
            la 7 "extern " s= not if r ret end
            # (RET (*NAME)(PARAMS): the result, then the parameters)
            la ll '(' index_of_byte
            let star in
                star 0 > and-if la star + 1 + ll star - 1 - ltrim "*" starts_with? end if
                    la ll "(" star 1 + index_of_from la ll ")" last_index_of
                    let open close in
                        open 0 > close open > and if
                            1 r.kind!
                            la 7 + star 7 - rp-trim
                            let ra rn in ra r.result! rn r.result_len! end
                            la open + 1 + close open - 1 - rp-trim
                            let pa pn in pa r.params! pn r.params_len! end
                            r ret
                        end
                    end
                end
            end
            0 -1
            let open close in
                ll for ll r@ - la over + u8@ '(' == open 0 == and if open! else drop end end
                ll for r@ 1 - la over + u8@ ')' == close 0 < and if close! else drop end end
                open 0 > close open > and if
                    # (the name: just before the parenthesis)
                    open wn - 7 >= and-if la open + wn - wn wa wn s= end if
                        1 r.kind!
                        la 7 + open wn - 7 - rp-trim
                        let ra rn in ra r.result! rn r.result_len! end
                        la open + 1 + close open - 1 - rp-trim
                        let pa pn in pa r.params! pn r.params_len! end
                    end
                    r ret
                end
            end
            # (extern NAME IN OUT: its tokens)
            la 7 + ll 7 -
            let a n in
                0 0
                let k ia in
                    4 for
                        a n rp-first-token
                        let xa xn in
                            xn 0 == if break end
                            k 1 == if xa xn rp-parse-dec if r.ins! 1 ia! else drop end end
                            k 2 == ia and if xa xn rp-parse-dec if r.outs! 2 r.kind! else drop end end
                            1 k+!
                            xa xn + a - n swap - xa xn + a!
                            n!
                        end
                    end
                end
            end
        end
        r
    end
end

# :stack: <depth> and the values (a negative or large cell with its hex too),
# each with its type behind it when that is known.
[*] -> [*]
word rp-show-stack
    ct-sp @ ct-stack - 16 /
    let nv in
        nv 0 == if "\e[2m" "<empty stack>" rp-say ret end
        ct-tb-n @
        let s in
            "\e[2m" tb-rp-c '<' tb-byte nv tb-dec '>' tb-byte "\e[0m" tb-rp-c
            nv for
                # (a struct, a name, a text by the cell's kind)
                nv r@ - ct-tb-n @ let i from in
                    i ko-show if i from ko-show-type continue end
                    ct-stack i Value.[]
                    let v:Value in
                        ' ' tb-byte
                        v.kind@ 0 == if
                            v.payload@
                            let x in
                                x 0 < x 0xffff > or if
                                    x tb-rp-udec " (0x" tb-append x tb-rp-uhex ')' tb-byte
                                else
                                    x tb-dec
                                end
                            end
                        else
                            v.kind@ 1 == if
                                '"' tb-byte v.payload@ str-text tb-append '"' tb-byte
                            else
                                "<value>" tb-append
                            end
                        end
                        i from ko-show-type
                    end
                end
            end
            '\n' tb-byte
            ct-tb s + ct-tb-n @ s - out-text
            ct-tb-n s !
        end
    end
end

# :words [filter]: the defined words' names, sorted, in columns as wide as
# the longest and two more, over 80 columns, then their count.
[*, a:ptr | n:int] -> [*]
word repl-words
    list-make
    let fa fn l:CtList in
        nwords @ for
            dict nwords @ r@ - Entry.[]
            let e in
                e Entry.name@ e Entry.name_len@
                let na nn in
                    nn 0 > nn 2 < or-if na 2 "__" s= not end and
                    fn 0 == or-if na nn fa fn has-text? end and
                    e Entry.seen@ and if
                        l na nn rp-push
                    end
                end
            end
        end
        l.count@ 0 == if "\e[2m" "no matching words" rp-say ret end
        l sort-strings
        # (the names once each)
        list-make 0 0
        let u:CtList pa pn in
            l.count@ for
                l l.count@ r@ - list-text
                let na nn in
                    na nn pa pn s= not if
                        u na nn rp-push
                        na pa! nn pn!
                    end
                end
            end
            0
            let w in
                u.count@ for u r@ 1 - list-text nip w max w! end
                2 w+!
                80 w / 1 max
                let cols in
                    0
                    let i in
                        while i u.count@ < do
                            ct-tb-n @
                            let s in
                                cols for
                                    i cols + r@ - u.count@ <
                                    if
                                        i cols + r@ -
                                        let k in
                                            k i > if "  " tb-append end
                                            u k list-text
                                            let na nn in
                                                na nn tb-append
                                                w nn - for ' ' tb-byte end
                                            end
                                        end
                                    end
                                end
                                while ct-tb-n @ s > and-if ct-tb ct-tb-n @ + 1 - u8@ ' ' == end do ct-tb-n ct-tb-n @ 1 - ! end
                                '\n' tb-byte
                                ct-tb s + ct-tb-n @ s - out-text
                                ct-tb-n s !
                            end
                            cols i+!
                        end
                    end
                end
                ct-tb-n @
                let s in
                    '(' tb-byte u.count@ tb-dec " words)" tb-append
                    "\e[2m" ct-tb s + ct-tb-n @ s - rp-say
                    ct-tb-n s !
                end
            end
        end
    end
end

# word 'NAME' not found, in red.
[*, a:ptr | n:int] -> [*]
word rp-not-found
    ct-tb-n @
    let a n s in
        "word '" tb-append a n tb-append "' not found" tb-append
        "\e[31m" ct-tb s + ct-tb-n @ s - rp-say
        ct-tb-n s !
    end
end

# A line in a colour: the texts and the name between them.
[*, code:ptr, n:int, before:ptr, bn:int, name:ptr, nn:int, after:ptr | an:int] -> [*]
word rp-say-word
    ct-tb-n @
    let ca cn ba bn wa wn aa an s in
        ba bn tb-append wa wn tb-append aa an tb-append
        ca cn ct-tb s + ct-tb-n @ s - rp-say
        ct-tb-n s !
    end
end

# :type: the word's kind, tags, and its signature (an extern) or source.
[*, a:ptr | n:int] -> [*]
word rp-type
    let wa wn in
        wa wn find-name
        dup 0 == if
            drop
            # (a built-in: its kind only)
            wa wn ct-builtin-id if
                "  " out-text "\e[1m" rp-c wa wn out-text "\e[0m" rp-c
                "  " out-text "\e[36m" rp-c "builtin" out-text "\e[0m" rp-c "\n" out-text
                ret
            end
            wa wn rp-not-found ret
        end
        wa wn rp-locate
        let e ta tn dl in
            # (its kind)
            ta tn dl rp-text-line
            let la ll in
                ll 0 < if 0 0 else la ll end
                let sa sn in
                    "word"
                    # (an :asm body: the definition's, wherever its text is)
                    e Entry.flags@ 16 band e syscall-entry @ == or if 2drop "asm" end
                    e Entry.kind@ 5 == e Entry.kind@ 1 == or e Entry.flags@ 2 band 0 != or if 2drop "macro" end
                    e extern? if 2drop "extern" end
                    let ka kn in
                        "  " out-text "\e[1m" rp-c wa wn out-text "\e[0m" rp-c
                        "  " out-text "\e[36m" rp-c ka kn out-text "\e[0m" rp-c "\n" out-text
                    end
                    ct-tb-n @
                    let s in
                        e Entry.flags@ 1 band if " immediate" tb-append end
                        e Entry.flags@ 4 band if " compile-only" tb-append end
                        e Entry.kind@ 2 == sn 7 >= and-if sa 7 "inline " s= end or if " inline" tb-append end
                        e Entry.prio@ if " priority=" tb-append e Entry.prio@ tb-dec end
                        ct-tb-n @ s > if
                            "  " out-text "\e[2m" rp-c "  tags: " out-text "\e[0m" rp-c "\e[33m" rp-c
                            ct-tb s + 1 + ct-tb-n @ s - 1 - out-text "\e[0m" rp-c "\n" out-text
                        end
                        ct-tb-n s !
                    end
                end
            end
            ta 0 == if ret end
            e extern? if
                ta tn dl wa wn rp-extern
                let x:ExternLine in
                    x.kind@ 1 == if
                        "  " out-text "\e[2m" rp-c "  sig:  " out-text "\e[0m" rp-c "\e[32m" rp-c
                        x.result@ x.result_len@ out-text " " out-text wa wn out-text "(" out-text
                        x.params@ x.params_len@ out-text ")" out-text "\e[0m" rp-c "\n" out-text
                        ret
                    end
                    x.kind@ 2 == if
                        ct-tb-n @
                        let s in
                            "  " tb-append "\e[2m" tb-rp-c "  args: " tb-append "\e[0m" tb-rp-c
                            x.ins@ tb-dec " in, " tb-append x.outs@ tb-dec " out\n" tb-append
                            ct-tb s + ct-tb-n @ s - out-text
                            ct-tb-n s !
                        end
                        ret
                    end
                end
            end
            # (the effect above it)
            e lw-rec Def.effect@ dup if
                let f:Effect in "    " out-text "\e[2m" rp-c f.text@ f.text_len@ ef-one-line out-text "\e[0m" rp-c "\n" out-text end
            else drop end
            ta tn dl rp-def-source
            let src:CtList in
                src.count@ 12 <= if src.count@ else 10 end
                let shown in
                    shown for
                        "    " out-text "\e[2m" rp-c src shown r@ - list-text out-text "\e[0m" rp-c "\n" out-text
                    end
                    shown src.count@ < if
                        ct-tb-n @
                        let s in
                            "    " tb-append "\e[2m" tb-rp-c "... (" tb-append src.count@ tb-dec " lines total)" tb-append
                            "\e[0m" tb-rp-c '\n' tb-byte
                            ct-tb s + ct-tb-n @ s - out-text
                            ct-tb-n s !
                        end
                    end
                end
            end
        end
    end
end

# :doc (the comment lines above the definition, in order) or :effect (the one
# above it; an extern's C signature; the cells ct-definition-set-effect
# declared).
[*, word-a:ptr, word-n:int | effect:int] -> [*]
word rp-doc
    let wa wn eff in
        wa wn find-name
        dup 0 == if
            drop
            # (a built-in: no comment of its own)
            wa wn ct-builtin-id if
                eff if
                    "no effect for '" out-text wa wn out-text "'\n" out-text
                else
                    "\e[2m" "no documentation comment for '" wa wn "'" rp-say-word
                end
                ret
            end
            wa wn rp-not-found ret
        end
        wa wn rp-locate
        let e ta tn dl in
            eff ta 0 != and e extern? and if
                ta tn dl wa wn rp-extern
                let x:ExternLine in
                    x.kind@ 1 == if
                        "[" out-text x.params@ x.params_len@ out-text "] -> [" out-text
                        x.result@ x.result_len@ out-text "]  (C function)\n" out-text ret
                    end
                    x.kind@ 2 == if
                        ct-tb-n @
                        let s in
                            x.ins@ tb-dec " in -> " tb-append x.outs@ tb-dec " out\n" tb-append
                            ct-tb s + ct-tb-n @ s - out-text
                            ct-tb-n s !
                        end
                        ret
                    end
                end
            end
            # (an effect above it: said first, the comment is above that)
            e extern? if 0 else e lw-rec Def.effect@ end dup if
                let f:Effect in
                    eff not if wa wn out-text " " out-text end
                    f.text@ f.text_len@ ef-one-line out-text "\n" out-text
                    eff if ret end
                    # (counted from the word: a session's text has the comment typed before)
                    dl e lw-rec Def.line@ f.line@ - - 1 max dl!
                end
            else drop end
            ta and-if e lw-rec Def.effect@ 0 != end
            let found in
                ta and-if eff not end if
                    ta tn dl rp-doc-lines let doc:CtList in
                        doc.count@ for i in doc i list-text out-text "\n" out-text 1 found! end
                    end
                end
                found if ret end
                # (no comment: what compile-time code gave it)
                eff if wa wn ks-find dup if dup GivenEffect.written@ swap GivenEffect.written_len@ else 0 end else e dc-find end
                dup if out-text "\n" out-text ret end 2drop
                eff if e effect-of else 0 end
                dup if
                    ct-tb-n @
                    let x:SetEffect s in
                        x.ins@ tb-dec " in -> " tb-append x.outs@ tb-dec " out\n" tb-append
                        ct-tb s + ct-tb-n @ s - out-text
                        ct-tb-n s !
                    end
                    ret
                end
                drop
                eff if
                    "no effect for '" out-text wa wn out-text "'\n" out-text
                    ret
                end
                "\e[2m" "no documentation comment for '" wa wn "'" rp-say-word
            end
        end
    end
end

# The text written to the file (C string path).
[*, path:ptr, a:ptr | n:int] -> [* | ok:bool]
word rp-write
    let p a n in
        p 0x241 420 syscall.open
        dup 0 < if drop 0 ret end
        let fd in
            fd a n write-all
            fd syscall.close drop
        end
        1
    end
end

# The session's source written to its file (a main added for a program:
# with-main).
[* | with-main:int] -> [*]
word rp-write-source
    let wm in
        rp-source
        let a n in
            rp @ ReplSession.path@ oa-mkdirs
            wm and-if a n rp-defines-main? not end if
                ct-tb-n @
                let s in
                    a n tb-append "\nword main 0 end\n" tb-append
                    rp @ ReplSession.path@ ct-tb s + ct-tb-n @ s - rp-write drop
                    ct-tb-n s !
                end
            else
                rp @ ReplSession.path@ a n rp-write drop
            end
        end
    end
end

# The child's end: its wait status.
[* | pid:int] -> [* | status:int]
word rp-wait
    16 ct-alloc
    let pid st in
        st 0 !
        begin
            pid st 0 0 syscall.wait4
            -4 != if break end
        again
        st @
    end
end

# The program run to its end: its wait status (-1: no process).  quiet: 1 its output to
# /dev/null, 3 its messages too.
[*, file:ptr, args:ptr | quiet:int] -> [* | status:int]
word rp-exec
    let file av quiet in
        syscall.fork
        dup 0 == if
            drop
            quiet if
                "/dev/null" c-copy 1 0 syscall.open
                dup 0 >= if
                    dup 1 syscall.dup2 drop
                    quiet 2 band if dup 2 syscall.dup2 drop end
                end
                drop
            end
            file av envp syscall.execve drop
            127 exit
        end
        dup 0 < if drop -1 ret end
        rp-wait 0xffff band
    end
end

# l2s (this one) run on the session's source with the options (a list),
# its output, and its messages when quiet is 3, to /dev/null.
[*, opts:CtList | quiet:int] -> [* | ok:bool]
word rp-compile
    let opts:CtList quiet in
        opts.count@ nincs @ 2 * + 4 + 8 * ct-alloc
        let av in
            av "l2s" c-copy !
            av 8 + rp @ ReplSession.path@ !
            2
            let k in
                opts.count@ for
                    av k 8 * + opts opts.count@ r@ - list-text drop !
                    1 k+!
                end
                nincs @ 2 > if
                    nincs @ 2 - for
                        nincs @ r@ - incs entry dup Text.at@ swap Text.len@
                        let ia in_ in
                            av k 8 * + "-I" c-copy !
                            av k 1 + 8 * + ia in_ c-copy !
                            2 k+!
                        end
                    end
                end
                av k 8 * + 0 !
            end
            l2s-exe av quiet rp-exec 0 ==
        end
    end
end

# :find EXAMPLE: the words, the library's and the session's, that do what it
# says (stdlib/plugins/find.sl, in a program built of them all).
[*, a:ptr | n:int] -> [*]
word rp-find
    let ea en in
        en 0 == if "\e[31m" "[repl] usage: :find 3 4 -> 7" rp-say ret end
        rp-source ct-tb-n @
        let a n s in
            "import find_all.sl\n" tb-append a n tb-append
            a n rp-defines-main? not if "\nword main 0 end\n" tb-append end
            ct-tb s + ct-tb-n @ s -
            let ta tn in
                rp @ ReplSession.dir@ dup strlen tb-append "/session.sl" tb-append 0 tb-byte
                ct-tb-n @
                let t in
                    rp @ ReplSession.dir@ dup strlen tb-append "/find" tb-append 0 tb-byte
                    s tn + tb-text-at t tb-text-at
                    let src prog in
                        src oa-mkdirs
                        src ta tn rp-write drop
                        ct-tb-n s !
                        list-make rp @ ReplSession.path@
                        let opts was in
                            opts "-p" rp-push opts "find" rp-push opts "-o" rp-push opts prog dup strlen rp-push
                            opts "--temp-dir" rp-push opts rp @ ReplSession.dir@ dup strlen rp-push
                            rp @ src ReplSession.path!
                            opts 3 rp-compile
                            rp @ was ReplSession.path!
                            not if "\e[31m" "[repl] cannot compile the session" rp-say ret end
                        end
                        32 ct-alloc
                        let av in
                            av prog ! av 8 + "--" c-copy ! av 16 + ea en c-copy ! av 24 + 0 !
                            prog av 0 rp-exec drop
                        end
                    end
                end
            end
        end
    end
end

# A copy of the C string at a place in the text buffer.
[* | at:int] -> [* | text:ptr]
word tb-text-at ct-tb + dup strlen c-copy end

# :asm: the code the word compiles to, from its label to the next word's
# (the session's source built with every word kept).
[*, a:ptr | n:int] -> [*]
word rp-asm
    let wa wn in
        wa wn find-name 0 == if wa wn rp-not-found ret end
        1 rp-write-source
        ct-tb-n @
        let s in
            rp @ ReplSession.dir@ dup strlen tb-append "/repl.asm" tb-append 0 tb-byte
            s tb-take str-text drop
        end
        list-make
        let ap opts in
            opts "--emit-asm" rp-push opts "--no-dce" rp-push opts "--no-cache" rp-push
            opts "-o" rp-push opts ap dup strlen rp-push
            opts 1 rp-compile not if "\e[31m" "[repl] cannot compile the session" rp-say ret end
            ap file-read
            ct-tb-n @
            let ta tn s in
                "w_" tb-append wa wn tb-rp-label ':' tb-byte
                ct-tb s + ct-tb-n @ s -
                0 0 0
                let la ll found i first in
                    s ct-tb-n @ +
                    let os in
                        while i tn < do
                            i
                            while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                            let e in
                                ta i + e i -
                                let xa xn in
                                    found not if
                                        xa xn la ll s= if 1 found! xa xn tb-append end
                                    else
                                        xn 3 >= and-if xa 2 "w_" s= and-if xa xn + 1 - u8@ ':' == end end
                                        xn 12 >= and-if xa 12 "; __ORIGIN__" s= end or if break end
                                        '\n' tb-byte xa xn tb-append
                                    end
                                end
                                e 1 + i!
                            end
                        end
                        found if
                            while ct-tb-n @ os > and-if ct-tb ct-tb-n @ + 1 - u8@ is? [' ' | '\t' |
                                '\r' | '\n'] end do
                                ct-tb-n ct-tb-n @ 1 - !
                            end
                            '\n' tb-byte
                            ct-tb os + ct-tb-n @ os - out-text
                        else
                            "[repl] '" out-text wa wn out-text "' has no code of its own (an intrinsic, or inlined)\n" out-text
                        end
                    end
                end
                ct-tb-n s !
            end
        end
    end
end

# The REPL started again in this process (execve), the variable set in
# its environment: L2_REPL_RESET for a fresh session, L2_REPL_RELOAD the
# edited source's path; the editor in L2_REPL_EDITOR.  With marks, in the
# process waiting at the first one, so that none waits on.
[*, var:ptr, vn:int, value:ptr | valn:int] -> [*]
word rp-restart
    let va vn xa xn in
        rp-mark @
        let m:ReplMark in
            m if
                while m.prev@ do m.prev@ m! end
                m 2 va vn xa xn rp-go-back
            end
        end
        rp @ ReplSession.line@ le_history_save
        0
        let n in
            envp
            while dup @ do 8 + 1 n+! end
            drop
            n 4 + 8 * ct-alloc 0
            let env k in
                n for
                    envp n r@ - 8 * + @
                    let v in
                        v dup strlen
                        let a l in
                            l 8 >= and-if a 8 "L2_REPL_" s= end not if
                                env k 8 * + v ! 1 k+!
                            end
                        end
                    end
                end
                ct-tb-n @
                let s in
                    va vn tb-append '=' tb-byte xa xn tb-append 0 tb-byte
                    env k 8 * + s tb-take str-text drop ! 1 k+!
                end
                ct-tb-n @
                let s in
                    "L2_REPL_EDITOR=" tb-append rp @ ReplSession.editor@ str-text tb-append 0 tb-byte
                    env k 8 * + s tb-take str-text drop ! 1 k+!
                end
                ct-tb-n @
                let s in
                    "L2_REPL_STACK=" tb-append rp @ ReplSession.autostack@ if "1" else "0" end tb-append 0 tb-byte
                    env k 8 * + s tb-take str-text drop ! 1 k+!
                end
                env k 8 * + 0 !
                l2s-exe argv env syscall.execve drop
                "\e[31m" "[repl] cannot restart" rp-say
            end
        end
    end
end

# The two C-string paths name the same file (its device and inode).
[*, path:ptr | path2:ptr] -> [* | bool]
word rp-same-file?
    Stat.size ct-alloc Stat.size ct-alloc
    let p q sp:Stat sq:Stat in
        p sp syscall.newstat 0 != if 0 ret end
        q sq syscall.newstat 0 != if 0 ret end
        sp.dev@ sq.dev@ == sp.ino@ sq.ino@ == and
    end
end

# :edit [file]: the session's source written, the editor run on it (or on
# the file), and the session reloaded from it when it was the session's.
[*, a:ptr | n:int] -> [*]
word rp-edit
    let fa fn in
        0 rp-write-source
        fn if fa fn c-copy else rp @ ReplSession.path@ end
        let target in
            target 0 syscall.access 0 != if
                target oa-mkdirs
                target 0x441 420 syscall.open dup 0 >= if syscall.close drop else drop end
            end
            ct-tb-n @
            let s in
                rp @ ReplSession.editor@ str-text tb-append " \"$1\"" tb-append 0 tb-byte
                s tb-take str-text drop
            end
            6 8 * ct-alloc
            let cmd av in
                av "sh" c-copy ! av 8 + "-c" c-copy ! av 16 + cmd !
                av 24 + "sh" c-copy ! av 32 + target ! av 40 + 0 !
                syscall.fork
                dup 0 == if
                    drop "/bin/sh" c-copy av envp syscall.execve drop 127 exit
                end
                dup 0 < if drop 0x7f00 else rp-wait end
                let st in
                    st 0x7f band 0 != st 8 shr 255 band 127 == or if
                        "\e[31m" "[repl] failed to launch editor: " rp @ ReplSession.editor@ str-text "" rp-say-word
                        ret
                    end
                end
            end
            target rp @ ReplSession.path@ rp-same-file? if
                "L2_REPL_RELOAD" rp @ ReplSession.path@ dup strlen rp-restart
            end
        end
    end
end

global rp-top     # the session's first process, the shell's child (0: no input yet)
global rp-head    # shared: its child the session goes on in (0: the one it made last)
global rp-dying   # the one of them ended last (0: none)
global rp-prev    # the process that made this one, as it was before the last input (0: none)

[*] -> [* | int]
inline word RP-BACK-SIZE 0x100000 end
[*] -> [* | int]
inline word RP-BACK-EXIT 90 end    # the status of a process that ends for another to go on

global rp-back              # (a ReplBack)
global rp-mark              # the newest mark
global rp-defs-n            # how many definitions, imports and files the inputs made or
global rp-imports-n         # loaded, and texts went to running programs
global rp-loads-n
global rp-sent-n
global top-call             # the reader at a macro called in the text's top-level code (top-code?)
global top-call-words       # and the words there were
global rp-input             # the input's text while it is read
global ct-args-cells        # sys_argc and sys_argv in compile-time code's memory

# The state before the last input is no longer needed: its process, which
# only waits, is ended, and the session's first adopts this one (else each
# input would leave a process, and the next one take longer to start).
[*] -> [*]
word rp-drop-prev
    rp-prev @
    let prev in
        prev 0 == prev rp-top @ == or rp-head @ 0 == or if ret end
        0 rp-prev!
        # (only while it is the parent: its number may be another's now)
        syscall.getppid prev != if ret end
        rp-head @ syscall.getpid !
        prev 9 syscall.kill drop
        prev rp-dying!
    end
end

# This process's end.  The one it ended in rp-drop-prev may not be gone yet,
# and would take the status with it: it is waited for.
[* | status:int] -> [*]
word rp-end
    while rp-dying @ and-if syscall.getppid rp-dying @ == end do syscall.sched_yield drop end
    exit
end
noreturn

# In the first process: the end of the child the session goes on in, the one
# made or one adopted since; others' (a program an input left) are passed
# over.
[* | pid:int] -> [* | status:int]
word rp-reap
    16 ct-alloc
    let pid st in
        begin
            st 0 !
            -1 st 0 0 syscall.wait4
            let q in
                q 0 < q -4 != and if 0 ret end
                q rp-head @ @ dup 0 == if drop pid end == if st @ ret end
            end
        again
    end
end

# What follows runs in a child process (1) that goes on as the prompt
# when it succeeds; when it fails (an error ends l2s) the parent, as it
# was before, goes on (0, its stack emptied).  Three processes at most: the
# first, the prompt before the input and the input's.
[*] -> [* | child:int]
word rp-fork
    syscall.getpid
    let me in
        rp-top @ 0 == if
            me rp-top!
            0 4096 3 0x21 -1 0 syscall.mmap dup 0 < if drop 0 end rp-head!
            # (PR_SET_CHILD_SUBREAPER)
            rp-head @ if 36 1 0 0 0 syscall.prctl 0 < if 0 rp-head! end end
        else
            rp-drop-prev
        end
        me rp-top @ == rp-head @ 0 != and
        let first in
            first if rp-head @ 0 ! end
            syscall.fork
            dup 0 == if
                drop me rp-prev! 0 rp-dying!
                first if rp-head @ syscall.getpid ! end
                1 ret
            end
            dup 0 < if drop 1 ret end
            first if rp-reap else rp-wait end
        end
    end
    let st in
        st 0xffff band 0 == if 0 rp-end end
        st rp-going-back? if RP-BACK-EXIT rp-end end
        ct-sp ct-stack !
        0
    end
end

# A child's wait status: it ended for the session to go on at a mark, or to
# start again.
[* | st:int] -> [* | bool]
word rp-going-back?
    0xffff band RP-BACK-EXIT 8 shl == rp-back @ and and-if rp-back @ ReplBack.act@ 0 != end
end

# ---- :mark and :forget: a process waits at each mark -----------------------

# This process ended, for the one waiting at the mark to go on (act 1), or to
# start the session again with the variable set (2).
[*, mark:ReplMark, act:int, var:ptr, vn:int, value:ptr | valn:int] -> [*]
word rp-go-back
    rp-back @ ReplBack.size +
    let m:ReplMark act va vn xa xn to in
        rp-back @ rp @ ReplSession.line@ m.lines@
        let b:ReplBack le i in
            rp-defs-n @ m.defs@ - b.defs! rp-imports-n @ m.imports@ - b.imports!
            rp-loads-n @ m.loads@ - b.loads! rp-sent-n @ m.sent@ - b.sent!
            rp @ ReplSession.autostack@ b.autostack! rp @ ReplSession.pid@ b.pid!
            rp @ ReplSession.editor@ str-text
            let ea en in ea to en copy-bytes en to+! en b.editor_len! end
            va to vn copy-bytes vn to+! vn b.var_len!
            xa to xn copy-bytes xn to+! xn b.value_len!
            # (the oldest lines go when there is no room)
            0
            le le_history_count
            let len k in
                while k i > and-if le k 1 - le_history_get nip 1 + len + to + rp-back @ RP-BACK-SIZE + < end do
                    -1 k+!
                    le k le_history_get nip 1 + len+!
                end
                len b.lines_len!
                le le_history_count k - for
                    le dup le_history_count r@ - le_history_get
                    let la ln in
                        la to ln copy-bytes to ln + '\n' u8! ln 1 + to+!
                    end
                end
            end
            m.level@ b.level! act b.act!
        end
    end
    RP-BACK-EXIT rp-end
end

# In the process that goes on at a mark: the settings and the lines typed
# since are the session's.
[*] -> [*]
word rp-take-back
    rp-back @ dup ReplBack.size +
    let b:ReplBack at in
        b.act@
        let act in
            0 b.act! rp-sent-n b.sent@ +!
            rp @ b.autostack@ ReplSession.autostack! rp @ b.pid@ ReplSession.pid!
            rp @ ReplSession.editor@ str-text at b.editor_len@ s= not if
                rp @ at b.editor_len@ ct-str ReplSession.editor!
            end
            at b.editor_len@ + b.var_len@ + b.value_len@ +
            dup b.lines_len@ +
            let i e in
                while i e < do
                    i
                    while dup u8@ '\n' != do 1 + end
                    let z in rp @ ReplSession.line@ i z i - le_history_add z 1 + i! end
                end
            end
            act 2 == if
                at b.editor_len@ +
                let va in va b.var_len@ va b.var_len@ + b.value_len@ rp-restart end
            end
        end
    end
end

# "3 imports", after a comma when the text from s on is not empty; nothing
# for 0.
[*, s:int, n:int, what:ptr | len:int] -> [*]
word tb-rp-count
    let s n wa wn in
        n 0 <= if ret end
        ct-tb-n @ s > if ", " tb-append end
        n tb-udec ' ' tb-byte wa wn tb-append n 1 != if 's' tb-byte end
    end
end

# "2 definitions, 1 import" (none: "").
[*, defs:int, imports:int | loads:int] -> [*, a:ptr | n:int]
word rp-counts
    ct-tb-n @
    let d i l s in
        s d "definition" tb-rp-count s i "import" tb-rp-count s l "loaded file" tb-rp-count
        s tb-take str-text
    end
end

# The mark of that name (0: none).
[*, a:ptr | n:int] -> [* | mark:ReplMark]
word rp-find-mark
    rp-mark @
    let a n m:ReplMark in
        while m and-if m.name@ str-text a n s= not end do m.prev@ m! end
        m
    end
end

# :mark [NAME]: this process waits, with the session as it is now, and the
# session goes on in a child; :forget ends that, and the process goes on.
# Without a name the mark's is its number.
[*, a:ptr | n:int] -> [*]
word rp-set-mark
    rp-mark @ dup if ReplMark.level@ end 1 +
    ct-free @ rp @ ReplSession.editor@
    let a n level from ed in
        n 0 == if
            level
            let k in
                begin
                    ct-tb-n @ let s in k tb-udec s tb-take str-text end n! a!
                    a n rp-find-mark 0 == if break end
                    1 k+!
                again
            end
        elif a n rp-find-mark if
            "\e[31m" "[repl] there is a mark '" a n "' already (:forget goes back to it)" rp-say-word ret
        end
        rp-back @ 0 == if
            0 RP-BACK-SIZE 3 0x21 -1 0 syscall.mmap dup 0 < if drop 0 end rp-back!
            rp-back @ 0 == if "\e[31m" "[repl] no memory for a mark" rp-say ret end
        end
        # (the state before the last input is not needed any more)
        rp-top @ if rp-drop-prev end
        syscall.fork
        let pid in
            pid 0 < if "\e[31m" "[repl] no process for a mark" rp-say ret end
            pid 0 == if
                ReplMark.size halloc
                let m:ReplMark in
                    rp-mark @ m.prev! level m.level! a n ct-str m.name!
                    rp-defs-n @ m.defs! rp-imports-n @ m.imports! rp-loads-n @ m.loads! rp-sent-n @ m.sent!
                    rp @ ReplSession.line@ le_history_count m.lines!
                    rp-mark m !
                end
                # (the first process of a session of its own)
                0 rp-top! 0 rp-head! 0 rp-prev! 0 rp-dying!
                "\e[2m" "[repl] mark " a n " set; :forget goes back to it" rp-say-word
                ret
            end
            pid rp-wait
            let st in
                st 0xffff band 0 == if 0 rp-end end
                st rp-going-back? if
                    rp-back @ dup ReplBack.level@ level != if RP-BACK-EXIT rp-end end
                    let b:ReplBack in
                        b.defs@ b.imports@ b.loads@ rp-counts b.sent@
                        let ca cn sent in
                            rp-take-back
                            ct-tb-n @
                            let s in
                                a n tb-append ": " tb-append
                                cn if ca cn tb-append " forgotten" else "nothing was defined since" end tb-append
                                "\e[2m" "[repl] back at mark " s tb-take str-text "" rp-say-word
                            end
                            sent if "\e[2m" "[repl] what went to a running program (:attach) stays there" rp-say end
                        end
                    end
                else
                    ct-tb-n @
                    let s in
                        a n tb-append " (its process: " tb-append
                        st 0x7f band dup if "signal " else drop st 8 shr 255 band "exit " end tb-append tb-udec ')' tb-byte
                        "\e[31m" "[repl] the session ended; back at mark " s tb-take str-text "" rp-say-word
                    end
                end
            end
            # (what the messages took)
            rp @ ReplSession.editor@ ed == if from ct-give-back end
        end
    end
end

# :forget [NAME]: back to the mark (the newest one), which goes too.
[*, a:ptr | n:int] -> [*]
word rp-forget
    rp-mark @ 0 == if 2drop "\e[31m" "[repl] no mark to go back to (:mark sets one)" rp-say ret end
    let a n in
        n if a n rp-find-mark else rp-mark @ end
        let m in
            m 0 == if "\e[31m" "[repl] no mark '" a n "' (:marks lists them)" rp-say-word ret end
            m 1 0 0 0 0 rp-go-back
        end
    end
end

# :marks: the marks, the newest first, and what was made since each.
[*] -> [*]
word rp-show-marks
    rp-mark @
    let m:ReplMark in
        m 0 == if "\e[2m" "[repl] no marks (:mark sets one)" rp-say ret end
        while m do
            rp-defs-n @ m.defs@ - rp-imports-n @ m.imports@ - rp-loads-n @ m.loads@ - rp-counts
            let ca cn in
                "  " out-text m.name@ str-text out-text
                cn if "  " out-text ca cn out-text " since" out-text end
                "\n" out-text
            end
            m.prev@ m!
        end
    end
end

# A file's text compiled into the session (its imports found from its
# directory), in a child (see rp-fork).
[*, path:ptr | n:int] -> [*]
word rp-load
    let pa pn in
        pa pn c-copy
        let p in
            144 ct-alloc
            let st in
                p st syscall.newstat 0 == and-if st Stat.mode@ 0xf000 band 0x8000 == end
            end
            not if "\e[31m" "[repl] file not found: " pa pn "" rp-say-word ret end
            p pn im-no-source? if ret end
            rp-fork if
                p file-read
                let ta tn in
                    ta tn pa pn compile-text
                    eval-read
                    rp @ ReplSession.loads@ ta tn rp-push rp-loads-n 1 +!
                end
                "\e[2m" "[repl] loaded " pa pn "" rp-say-word
            else
                "\e[31m" "[repl] failed to load " pa pn "" rp-say-word
            end
        end
    end
end

# The source the editor left, compiled again: its import lines the
# session's imports, the rest its definitions.
[*, path:ptr | n:int] -> [*]
word rp-reload
    let pa pn in
        pa pn c-copy file-read
        let ta tn in
            ta 0 == if "\e[31m" "[repl] failed to reload edited source: " pa pn "" rp-say-word ret end
            list-make ct-tb-n @ 0
            let imps:CtList s i in
                while i tn < do
                    i
                    while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                    let e in
                        ta i + e i -
                        let la ll in
                            0
                            while dup ll < and-if la over + u8@ is? [' ' | '\t'] end do 1 + end
                            let t in
                                ll t - 7 >= and-if la t + 7 "import " s= end if
                                    imps la t + ll t - rp-trim rp-push
                                else
                                    la ll tb-append '\n' tb-byte
                                end
                            end
                        end
                        e 1 + i!
                    end
                end
                imps.count@ if rp @ imps ReplSession.imports! end
                rp @ ReplSession.imports@
                let l:CtList in
                    l.count@ for
                        l l.count@ r@ - list-text ct-tb-n @
                        let ia in_ q in
                            ia in_ tb-append '\n' tb-byte
                            q tb-take str-text "<repl>" compile-text
                        end
                    end
                end
                s tb-take str-text rp-trim
                let ba bn in
                    bn if
                        rp-fork if
                            ba bn pa pn compile-text
                            eval-read
                            rp @ ReplSession.loads@ ba bn rp-push
                        end
                    end
                end
            end
        end
        "\e[2m" "[repl] reloaded session source from editor" rp-say
    end
end

# A command and what it does.
[*, cmd:ptr, cn:int, desc:ptr | dn:int] -> [*]
word rp-help-line
    let ca cn da dn in
        "  " out-text "\e[32m" rp-c ca cn out-text
        20 cn - 0 max for " " out-text end
        "\e[0m" rp-c " " out-text da dn out-text "\n" out-text
    end
end

# :help.
[*] -> [*]
word rp-help
    "\e[1m" "[repl] commands:" rp-say
    ":help" "show this help" rp-help-line
    ":stack" "display the data stack" rp-help-line
    ":autostack [on|off]" "show the stack after each line run (when not empty)" rp-help-line
    ":clear" "clear the data stack (keep definitions)" rp-help-line
    ":words [filter]" "list defined words (optionally filtered)" rp-help-line
    ":type <word>" "show word info / signature" rp-help-line
    ":doc <word>" "the documentation comment above the word's definition" rp-help-line
    ":effect <word>" "the word's stack effect" rp-help-line
    ":asm <word>" "the assembly the word compiles to" rp-help-line
    ":find <example>" "the words that do what it says: :find 3 4 -> 7" rp-help-line
    ":show" "display current session source" rp-help-line
    ":reset" "clear everything — fresh VM and dictionary" rp-help-line
    ":mark [name]" "remember the session as it is now" rp-help-line
    ":forget [name]" "go back to that mark (the newest one): definitions, values, stack" rp-help-line
    ":marks" "list the marks" rp-help-line
    ":save <file>" "write the session to a file, as it is now" rp-help-line
    ":open <file>" "go on with a saved session (it is code: only files you trust)" rp-help-line
    ":build <file> [word]" "make a program of the session that runs the word (main)" rp-help-line
    ":load <file>" "load a source file into the session" rp-help-line
    ":call <word>" "execute a word" rp-help-line
    ":edit [file]" "open session file or given file in editor" rp-help-line
    ":seteditor [cmd]" "show/set editor command (default from $EDITOR)" rp-help-line
    ":attach <pid>" "definitions go to the program of that id (built with --live) from now on" rp-help-line
    ":detach" "they are the session's again" rp-help-line
    ":quit | :q" "exit the REPL" rp-help-line
    "\e[1m" "[repl] free-form input:" rp-say
    "  definitions (word/:asm/extern/macro/struct/...) extend the session\n" out-text
    "  imports add to session imports\n" out-text
    "  other lines run immediately (values stay on the stack)\n" out-text
    "  multiline: a definition or block goes on until it is closed (or end lines with \\)\n" out-text
end

# The name as its label is written (letters, digits and _ kept, any other byte
# _ and its two hex digits; _ before a digit at the start; a for an empty
# name).
[*, a:ptr | n:int] -> [*]
word tb-rp-label
    let a n in
        n 0 == if 'a' tb-byte ret end
        a u8@ is? ['0'..'9'] if '_' tb-byte end
        n for
            a n + r@ - u8@
            let c in
                c is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_'] if
                    c tb-byte
                else
                    '_' tb-byte c 4 shr hex_char tb-byte c 15 band hex_char tb-byte
                end
            end
        end
    end
end

# Tab's candidates: the commands (after a :), else the words (the __ ones
# when the prefix starts so), each with a space after it.
[*, le:ptr, prefix:ptr | n:int] -> [*]
word rp-complete
    let le pa pn in
        pn 0 > and-if pa u8@ ':' == end if
            ":help:show:reset:load :call :edit :seteditor :quit:q:stack:words :type :doc :effect :asm :find :clear:autostack:attach :detach:mark:forget:marks:save :open :build "
            let ca cn in
                0
                let i in
                    while i cn < do
                        i 1 +
                        while dup cn < and-if ca over + u8@ ':' != end do 1 + end
                        let e in
                            ca i + e i -
                            let xa xn in
                                xn pn >= and-if xa pn pa pn s= end if le xa xn le_add_candidate end
                            end
                            e i!
                        end
                    end
                end
            end
            ret
        end
        pn 2 >= and-if pa 2 "__" s= end
        let under in
            nwords @ for
                dict nwords @ r@ - Entry.[]
                let e in
                    e Entry.seen@ if
                        e Entry.name@ e Entry.name_len@
                        let na nn in
                            nn pn >= and-if na pn pa pn s= end
                            nn 2 >= if na 2 "__" s= not else 1 end under or and
                            if
                                ct-tb-n @
                                let s in
                                    na nn tb-append ' ' tb-byte
                                    le ct-tb s + ct-tb-n @ s - le_add_candidate
                                    ct-tb-n s !
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The variable as a flag: 1 (1, true, yes, on), 0 (0, false, no, off, in any
# case), -1 (unset, or another value).
[*, a:ptr | n:int] -> [* | bool]
word rp-env-flag
    oa-getenv
    dup 0 == if drop -1 ret end
    dup strlen
    ct-tb-n @
    let a n s in
        n for a n + r@ - u8@ dup is? ['A'..'Z'] if 32 + end tb-byte end
        ct-tb s + n
        let la ll in
            ct-tb-n s !
            la ll "1" s= la ll "true" s= or la ll "yes" s= or la ll "on" s= or if 1 ret end
            la ll "0" s= la ll "false" s= or la ll "no" s= or la ll "off" s= or if 0 ret end
        end
        -1
    end
end

# Colours, decided by: L2_FORCE_COLOR, CLICOLOR_FORCE, NO_COLOR, CLICOLOR,
# then whether fd is a terminal.
[* | fd:Fd] -> [* | bool]
word color-on?
    let fd in
        "L2_FORCE_COLOR" rp-env-flag dup 0 >= if 1 == ret end drop
        "CLICOLOR_FORCE" rp-env-flag 1 == if 1 ret end
        "NO_COLOR" oa-getenv if 0 ret end
        "CLICOLOR" rp-env-flag 0 == if 0 ret end
        fd isatty
    end
end

# The session's record (see rp).
[*] -> [*]
word rp-init
    ReplSession.size ct-alloc
    let r:ReplSession in
        rp r !
        list-make r.imports! list-make r.loads! list-make r.defs!
        r.imports@ "import stdlib.sl" rp-push
        "L2_REPL_EDITOR" oa-getenv dup if dup u8@ 0 == if drop 0 end end
        dup 0 == if drop "EDITOR" oa-getenv dup if dup u8@ 0 == if drop 0 end end end
        dup 0 == if drop "vim" else dup strlen end
        ct-str r.editor!
        1 color-on? r.colors!
        "L2_REPL_STACK" rp-env-flag 1 == r.autostack!
        0 r.pid! 0 r.note!
        le_new r.line!
        opt-tmp @ dup 0 == if drop "build" c-string drop end
        dup r.dir!
        ct-tb-n @
        let t s in
            t dup strlen tb-append "/repl.sl" tb-append 0 tb-byte
            r.path.addr s tb-take str-text drop !
        end
        r.line@ le_tty? if
            ct-tb-n @
            let s in
                r.dir@ dup strlen tb-append "/repl_history" tb-append
                r.line@ s tb-take str-text le_history_file
            end
        end
    end
end

# The REPL's end: its history kept.
[*] -> [*]
word rp-quit
    rp @ ReplSession.line@ le_history_save
    0 rp-end
end

# :attach PID: the definitions typed from now on go to that program.
[*, a:ptr | n:int] -> [*]
word rp-attach
    0
    let a n pid in
        n for i in a i + u8@ '0' - dup 0 >= over 10 < and n 10 < and if pid 10 * + pid! else drop 0 pid! break end end
        pid 0 == if "\e[31m" "[repl] usage: :attach <pid>, a running program's built with --live" rp-say ret end
        # (an empty text: whether it answers)
        pid "<repl>" 1 "" live_send
        let r rn status in
            status 0 == if
                rp @ pid ReplSession.pid!
                "\e[2m" "[repl] definitions go to process " a n "; :detach ends it" rp-say-word
            else
                rn if r rn out-text r rn free else "\e[31m" "[repl] no program built with --live is process " a n "" rp-say-word end
            end
        end
    end
end

# A definition typed while attached: into the program; what it answers.
[*, a:ptr | n:int] -> [*]
word rp-send
    let a n in
        rp @ ReplSession.pid@ "<repl>" 1 a n live_send
        let r rn status in
            rn if r rn out-text r rn free end
            status 0 < if
                rp @ 0 ReplSession.pid!
                "\e[31m" "[repl] the program has ended: definitions are the session's again" rp-say ret
            end
            rp-sent-n 1 +!
        end
    end
end

# An input starting with :asm that is a definition (it has a body), not the
# command.
[*, a:ptr | n:int] -> [* | bool]
word rp-asm-definition?
    let a n in a n ":asm " starts_with? and-if a n '{' index_of_byte 0 >= end end
end

# A command (the input starting with :).
[*, a:ptr | n:int] -> [*]
word rp-command
    let ca cn in
        0
        while dup cn < and-if ca over + u8@ is? [' ' | '\t'] not end do 1 + end
        let cl in
            cl
            while dup cn < and-if ca over + u8@ is? [' ' | '\t'] end do 1 + end
            ca over + cn rot -
            let aa an in
                ca cl
                let c n in
                    c n ":quit" s= c n ":q" s= or if rp-quit end
                    c n ":type" s= c n ":doc" s= or c n ":effect" s= or c n ":asm" s= or
                    c n ":call" s= or c n ":load" s= or an 0 == and if
                        "\e[31m" "[repl] usage: " c n c n ":load" s= if " <file>" else " <word>" end rp-say-word
                        ret
                    end
                    c n ":attach" s= if aa an rp-attach ret end
                    c n ":detach" s= if rp @ 0 ReplSession.pid! "\e[2m" "[repl] definitions are the session's" rp-say ret end
                    c n ":help" s= if rp-help ret end
                    c n ":stack" s= if rp-show-stack ret end
                    c n ":autostack" s= if
                        aa an "on" s= if rp @ 1 ReplSession.autostack! end
                        aa an "off" s= if rp @ 0 ReplSession.autostack! end
                        an 0 == if rp @ ReplSession.autostack.addr dup @ not ! end
                        "\e[2m" "[repl] the stack after each line: " rp @ ReplSession.autostack@ if "on" else "off" end "" rp-say-word
                        ret
                    end
                    c n ":clear" s= if ct-sp ct-stack ! "\e[2m" "stack cleared" rp-say ret end
                    c n ":words" s= if aa an repl-words ret end
                    c n ":type" s= if aa an rp-type ret end
                    c n ":doc" s= if aa an 0 rp-doc ret end
                    c n ":effect" s= if aa an 1 rp-doc ret end
                    c n ":asm" s= if aa an rp-asm ret end
                    c n ":find" s= if aa an rp-find ret end
                    c n ":show" s= if
                        rp-source
                        let sa sn in
                            while sn 0 > and-if sa sn + 1 - u8@ is? [' ' | '\t' | '\r' | '\n'] end do
                                -1 sn+!
                            end
                            sa sn out-text "\n" out-text
                        end
                        ret
                    end
                    c n ":reset" s= if "L2_REPL_RESET" "1" rp-restart ret end
                    c n ":load" s= if aa an rp-load ret end
                    c n ":mark" s= if aa an rp-set-mark ret end
                    c n ":forget" s= if aa an rp-forget ret end
                    c n ":save" s= if aa an rp-save ret end
                    c n ":open" s= if aa an rp-open ret end
                    c n ":build" s= if aa an rp-build ret end
                    c n ":marks" s= if rp-show-marks ret end
                    c n ":call" s= if
                        aa an find-name 0 == if
                            aa an "main" s= if
                                "\e[31m" "[repl] cannot call main; no user-defined main present" rp-say
                            else
                                aa an rp-not-found
                            end
                            ret
                        end
                        rp-fork if aa an repl-eval end
                        ret
                    end
                    c n ":edit" s= if aa an rp-edit ret end
                    c n ":seteditor" s= if
                        an 0 == if
                            "[repl] editor: " out-text rp @ ReplSession.editor@ str-text out-text "\n" out-text
                        else
                            rp @ aa an ct-str ReplSession.editor!
                            "[repl] editor set to: " out-text aa an out-text "\n" out-text
                        end
                        ret
                    end
                    "\e[31m" "[repl] unknown command " c n " (:help lists them)" rp-say-word
                end
            end
        end
    end
end

# After an input run: the stack, under :autostack, when it was not a
# definition or an import and the stack is not empty.
[*, a:ptr | n:int] -> [*]
word rp-autostack
    rp @ ReplSession.autostack@ not if 2drop ret end
    ct-sp @ ct-stack - 0 == if 2drop ret end
    rp-trim rp-first-token
    2dup "import" s= if 2drop ret end
    rp-def-keyword? if ret end
    rp-show-stack
end

# How many definitions the input made, whose words are those from that one
# on: the names it has, 1 when all are made from others (an enum's).
[* | from:int] -> [* | n:int]
word rp-made
    0 0
    let from typed all in
        nwords @ from - for i in
            dict from i + Entry.[]
            let e:Entry in
                e.name_len@ 0 > and-if e.name_len@ 2 < or-if e.name@ 2 "__" s= not end end if
                    1 all!
                    e def-name-at addr-file dup if
                        dup File.path@ swap File.path_len@ "<repl>" s= if 1 typed+! end
                    else
                        drop
                    end
                end
            end
        end
        typed all max
    end
end

# An input that ran, whose words are those from that one on: an import kept
# in the session's imports, a definition in its definitions (a main
# replacing the one before).
[*, a:ptr, n:int | from:int] -> [*]
word rp-record
    let from in rp-trim from end
    let a n from in
        a n rp-first-token
        let fa fn in
            fa fn "import" s= if rp @ ReplSession.imports@ a n rp-push rp-imports-n 1 +! ret end
            rp-defs-n from rp-made fa fn rp-def-keyword? max +!
            fa fn rp-def-keyword? not if ret end
        end
        a n rp-defines-main? if
            rp @ ReplSession.defs@ list-make
            let old:CtList new in
                old.count@ for
                    old old.count@ r@ - list-text
                    let da dn in
                        da dn rp-defines-main? not if new da dn rp-push end
                    end
                end
                rp @ new ReplSession.defs!
            end
        end
        ct-tb-n @
        let s in
            rp @ ReplSession.note@ dup if str-text tb-append else drop end
            a n tb-append
            rp @ ReplSession.defs@ ct-tb s + ct-tb-n @ s - rp-push
            ct-tb-n s !
        end
    end
end

# The comment kept is used: nothing of its text stays (:build).
[*] -> [*]
word rp-note-gone
    rp @ ReplSession.note@ dup if str-text 0 fill-bytes else drop end
    rp @ 0 ReplSession.note!
end

# An input that is one line of comment: kept for the definition after it, as
# its documentation.
[*, a:ptr | n:int] -> [* | bool]
word rp-note?
    rp-trim
    let a n in
        n 0 == if 0 ret end
        a u8@ '#' != if 0 ret end
        n for i in a i + u8@ '\n' == if 0 ret end end
        ct-tb-n @
        let s in
            rp @ ReplSession.note@ dup if str-text tb-append else drop end
            a n tb-append '\n' tb-byte
            rp-note-gone
            rp @ ct-tb s + ct-tb-n @ s - ct-str ReplSession.note!
            ct-tb-n s !
        end
        1
    end
end

# --repl [FILE]: the prompt: definitions and the stack's values stay between
# inputs, a definition or block goes on until it is closed; FILE is loaded
# first; :help lists the commands. Each input runs in a child process that
# goes on as the prompt when it succeeds; when it fails (an error ends l2s)
# its parent, as it was before the input, goes on.
[*] -> [*]
word repl-run
    rp-init
    bw-load
    im-note-fds
    "import stdlib.sl\n" "<repl>" compile-text
    argv argc 1 + 8 * + im-session-args
    plg-list @ lint-want @ or if plg-load end
    "L2_REPL_RELOAD" oa-getenv "L2_REPL_RESET" oa-getenv
    let reload reset in
        reload if
            reload dup strlen rp-reload
        else
            reset if
                "\e[2m" "[repl] session reset — fresh VM and dictionary" rp-say
            else
                in-path @ if in-path @ dup strlen rp-load end
                "\e[1m" "[repl] L2 interactive (l2s) — type :help for commands, :quit to exit" rp-say
                "\e[2m" "[repl] state persists across evaluations; :reset to start fresh" rp-say
            end
        end
    end
    repl-loop
end

# The input is a definition with text in its body (raw-texts): 1 when its `end`
# is not there yet, -1 when it is; 0 when it is none.
[*, a:ptr | n:int] -> [* | int]
word rp-text-open
    over + over
    let a e t in
        while t e < and-if t u8@ 32 > end do 1 t+! end
        t a == or-if a e a t rt-opens? not end if 0 ret end
        a e line-end 1 + e min e 0 rt-end-line if -1 else 1 end
    end
end

# The prompt, until the input ends.
[*] -> [*]
word repl-loop
    rp @ ReplSession.line@ q( rp-complete ) le_set_completer
    ct-tb-n @
    let s in
        "\e[32m\e[1m" tb-rp-c "l2> " tb-append "\e[0m" tb-rp-c
        s tb-take str-text
    end
    ct-tb-n @
    let s in
        "\e[2m" tb-rp-c "... " tb-append "\e[0m" tb-rp-c
        s tb-take str-text
    end
    0 0
    let pa pn ca cn qa qn in
        begin
            rp @ ReplSession.line@ qn if ca cn else pa pn end 4 le_read
            let la ln in
                ln 0 < if "\n" out-text rp-quit end
                rp @ ReplSession.line@ le_interrupted? if 0 qn! continue end
                la ln rp-trim
                let ta tn in
                    qn 0 == tn 0 > and and-if ta u8@ ':' == ta tn rp-asm-definition? not and end if
                        ta tn rp-command
                        continue
                    end
                    tn 0 == if continue end
                end
                # (the pending input: its own buffer, past the builder's)
                qa 0 == if "the REPL's input" grow-table dup rp-input! qa! end
                ln 0 > and-if la ln + 1 - u8@ '\\' == end
                let more in
                    more if -1 ln+! end
                    la qa qn + ln copy-bytes
                    qa qn + ln + '\n' u8!
                    ln 1 + qn+!
                    more if continue end
                end
                # (a definition with text in its body is whole at its `end` line)
                qa qn rp-text-open dup 0 > if drop continue end
                0 == and-if qa qn repl-depth 0 > end if continue end
                # (an effect: its word comes yet)
                qa qn rp-past-effect rp-trim nip 0 == qa qn rp-trim nip 0 > and qa qn rp-open-bracket? or if continue end
                qa qn rp-note? if 0 qn! continue end
                rp @ ReplSession.pid@ and-if qa qn rp-trim rp-first-token rp-def-keyword? end if
                    qa qn rp-send
                    0 qn! continue
                end
                ct-free @ qn ct-alloc
                let mark ba in
                    qa ba qn copy-bytes
                    qn
                    let bn in
                        0 qn!
                        rp-fork if
                            nwords @ ba bn repl-eval
                            let from in ba bn from rp-record end
                            rp-note-gone
                            ba bn rp-autostack
                            # (nothing points to it)
                            ba bn 0 fill-bytes
                        else
                            # (it failed, in its process: nothing of it stays)
                            mark ct-give-back
                        end
                    end
                end
            end
        again
    end
end

# The checks of an input's words and code, from that definition on: an error
# (a word that does something else than its effect says) ends the input, so
# that the word is not defined.  In a process of their own: what they keep goes
# with it.
[* | first:int] -> [*]
word rp-check
    syscall.fork
    let first pid in
        pid 0 > if
            ct-free @ pid rp-wait swap ct-give-back
            0xffff band 256 == if 1 l2s-quit end
            ret
        end
        first fx-told! first kw-told!
        stack-checks
        dg-errs dg-errs @ chk-errs @ + !
        dg-errs @ 0 > opt-dfmt @ or if dg-finish
        else
            # (each input's warnings at once, without their count)
            2 dg-buf dg-n @ write-all dg-n 0 ! dg-warns 0 !
        end
        pid 0 == if 0 l2s-quit end
        0 fx-told! 0 kw-told!
    end
end

# An input: compiled as the library's eval reads a text (definitions
# compiled, the code outside them each run a word of its own, in order), then
# its code run on the stack the earlier inputs left, as a program runs (a
# string its address and length; not the definitions' macros).
[*, a:ptr | n:int] -> [*]
word repl-eval
    ct-rtstr 0 !
    nwords @
    let a n first in
        top-list @ 0 == if "top-list" grow-table top-list swap ! end
        top-cnt 0 !
        top-eval 2 !
        fv-done fv-n @ !
        # (the file of what is put at its end)
        plg-files nfiles @ ! at-end 0 !
        a n "<repl>" compile-text
        top-eval 0 !
        # (what compile-time code put at its end: a q( ... )'s word and block)
        tail-n @ if compile-tail end
        fv-nv @ if fv-define dg-errs @ 0 > if dg-finish end end
        eval-read
        first rp-check
        top-cnt @
        let k in
            0
            let i in
                while i k < do
                    # (its body read to where it ends, no end after it: the
                    # input's end ends it)
                    top-list @ i 8 * + @
                    # (only immediate words, which made nothing: they ran
                    # when it was read)
                    dup lw-rec dup Def.logged@ if dup Def.ops@ swap Def.ops_end@ == else drop 0 end if
                        drop
                    else
                        dup Entry.ct@
                        let rr:CtBody in
                            rr if rr.until@ rr.end! 4 rr.ends! end
                        end
                        dup ko-before dup repl-call ko-after
                    end
                    1 i+!
                end
            end
        end
        top-cnt 0 !
    end
end

# A run word of an input called on the session's stack.
[* | entry:Entry] -> [*]
word repl-call
    let e in
        ct-floor @ ct-args @ ct-eb-base @ emit-direct @
        let ofl oargs oeb odir in
            ct-floor ct-stack !
            ct-args 0 ! emit-direct 0 !
            ct-eb-base ct-eb-n @ !
            ct-rtstr 1 !
            e ct-call
            ct-rtstr 0 !
            ct-eb-n ct-eb-base @ !
            ct-floor ofl ! ct-args oargs ! ct-eb-base oeb ! emit-direct odir !
        end
    end
end

# ---- Definitions and files -------------------------------------------------

# The token is to be a word's name: one of a keyword could never be called.
[*] -> [*]
word callable-name
    tok @ tok-len @ let a n in
        # (these are read as more only at other places: such a word can be called)
        a n "struct" s= a n "cstruct" s= or a n "cunion" s= or a n "jmp" s= or not local-reserved? and
    end if
        ct-tb-n @
        let s in
            "[parser-definition-name-reserved] '" tb-append tok @ tok-len @ tb-append
            "' is a keyword and cannot be the name of a word: it could not be called" tb-append
            s tb-take str-text fail-tok
        end
    end
end

[*] -> [*]
word compile-word
    tok @ tok-line @ cur @ src-end @ lineno @ mdepth @ token
    let wa wl c0 e0 l0 d0 in
        tok-len @ 0 == if
            ct-tb-n @
            let s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append tb-dsp-at
                s tb-take str-text fail
            end
        end
        "import" tok= tok-line @ wl > and tok @ first-on-line? and if
            ct-tb-n @
            let s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append tb-dsp-at
                " (an import line follows it)" tb-append
                # (the import not read: the parser goes on at it)
                cur c0 ! src-end e0 ! lineno l0 ! mdepth d0 !
                s tb-take str-text fail
            end
        end
    end
    kw-addr tok @ !
    wordno nwords @ !
    last-on on @ !
    last-nrefs nrefs @ !
    add-word last-entry over ! last-def over !
    dup sbo-apply
    pres @ if dup Entry.flags.addr dup @ 512 bor ! pres 0 ! end
    dup "regular" publish-def
    dup ct-record
    # (a word followed by immediate or compile-only runs in the compiler:
    # its body is not compiled into the program; an error reading ahead is
    # in the definition)
    cur-def @ cur-def last-entry @ ! ct-word-ahead? swap cur-def swap !
    if
        6 Entry.kind!
        last-entry @ Entry.ct@ cur @ CtBody.until!
        "regular" wce-n swap ! wce-a swap !
        # (its body read now: the immediate words in it run before the
        # definition ends)
        rd-tok @ rd-len @ rd-line @ ct-reading @
        ct-reading last-entry @ Entry.ct@ !
        # (read in the definition: its errors name it)
        cur-def @ cur-def last-entry @ !
        last-entry @ Entry.ct@ ct-eager-logged
        swap cur-def swap ! >r
        ct-reading swap ! rd-line swap ! rd-len swap ! rd-tok swap !
        last-entry @ r> pv-form
        last-entry @ publish rd-tok 0 !
        ret
    end
    # (a compile-time one can take the place of a keyword: ct-control-register-override)
    callable-name
    put-def-label
    last-entry @ checks-enter
    li-enter wdepth 0 ! floor 0 ! lab-n 0 ! lab-floor 0 ! lab-x 0 ! lst-n 0 !
    # (a definition read while another is, by compile-time code: that one
    # is the parser's again after it; the scan of its blocks is a part of
    # its parse)
    cur-def @
    cur-def last-entry @ !
    elif-hint 0 !
    in-rword 1 ! ct-taint 0 !
    cur @ file @ >r >r
    last-entry @ lg-begin
    0 block-body expect-end
    r> r> last-entry @ word-literal-note
    # (a block compile-time code opened outside a definition is the innermost
    # still: the definition's end closes it, and the definition goes on to the
    # next end)
    while ctl-n @ ctl-base @ > and-if ctl-fr ctl-n @ 1 - BlockFrame.[] BlockFrame.frame@ 0 != end do
        # (its operations placed in the definition, the frame still open)
        ctl-top-frame as CtMap dup frame-check frame-close
        ctl-n ctl-n @ 1 - !
        0 block-body expect-end
    end
    last-entry @ swap lg-end
    cur-def swap !
    last-entry @ lab-check
    last-entry @ Entry.ct@ cur @ CtBody.until!
    in-rword 0 !
    rc-st? if 15 0 0 rc-put else
        checks-ret
        "    ret" say
    end
    last-entry @ checks-leave
    li-leave
    rc-end
    # (a word that uses a compile-only word is compile-only too: rejected only
    # where the program would run it)
    ct-taint @ if
        taints last-entry @ dict - Entry.size / Taint.[]
        let t:Taint in
            taint-name @ t.name! taint-len @ t.name_len! taint-file @ t.file!
            taint-line @ t.line! taint-col @ t.col! 1 t.has! taint-via @ t.via!
        end
        on last-on @ !
        last-entry @ rc-drop
        taint-keep-refs
        pushed -1 !
        last-entry @ 6 Entry.kind!
        last-entry @ -1 Entry.label!
        # (0x8000000: compile-only by what it calls alone, a runtime word
        # to the effect checks)
        last-entry @ 4 0x8000000 bor Entry.flags!
    end
    "regular" wce-n swap ! wce-a swap !
    last-entry @ 0 pv-form
    last-entry @ publish
end

[*] -> [* | p:ptr:rax]
inline :asm embeds { lea rax, [rel l2s_vars + 0x4980] } ;      # the embedded files, the last first (see embed-add)
[*] -> [* | p:ptr:rax]
inline :asm embeds-n { lea rax, [rel l2s_vars + 0x4988] } ;    # how many

# An embedded file added: its number.
[*, addr:ptr, n:int | path:ptr] -> [* | k:int]
word embed-add
    Embed.size ct-alloc
    let a n p r:Embed in
        a r.at! n r.len! p r.path!
        embeds-n @ r.number!
        0 r.label! 0 r.used!
        embeds @ r.prev!
        embeds r !
        embeds-n embeds-n @ 1 + !
        r.number@
    end
end

# The embedded file whose bytes are at addr (0: none).
[* | addr:ptr] -> [* | rec:Embed]
word embed-of
    embeds @
    let a r:Embed in
        while r do
            r.at@ a == if r ret end
            r.prev@ r!
        end
        0
    end
end

# The embedded file the token stands for: the string literal of
# compile-embed's text (a \, a byte 1 and the file's number); 0: another
# literal.
[*] -> [* | rec:Embed]
word embed-lit
    embeds @ 0 == if 0 ret end
    tok-len @ 5 >= and-if tok @ 1 + u8@ '\\' == tok @ 2 + u8@ 1 == and end not if 0 ret end
    0
    tok-len @ 4 - for 10 * tok @ tok-len @ + 1 - r@ - u8@ '0' - + end
    embeds @
    let k r:Embed in
        while r do
            r.number@ k == if r ret end
            r.prev@ r!
        end
        0
    end
end

# The path made absolute (a string).
[*, addr:ptr | n:int] -> [* | path:ptr]
word embed-abs
    ct-tb-n @
    let a n s in
        a u8@ '/' != if
            ct-tb s + 4096 syscall.getcwd 0 > if
                while ct-tb ct-tb-n @ + u8@ do ct-tb-n ct-tb-n @ 1 + ! end
                '/' tb-byte
            end
        end
        a n tb-append
        s tb-take
    end
end

# Under --watch, the file embedded told to it (watch-fd's descriptor), as
# a snapshot of meta/watch.sl has it: it is followed too.
[* | path:ptr] -> [*]
word embed-watched
    watch-fd
    let p fd in
        fd 0 < if ret end
        256 strbuf_new p str-text watch_line let sb in fd sb strbuf_str write-all sb strbuf_free end
    end
end

# The file named by the token cannot be embedded: at the token.
[*, text:ptr | n:int] -> [*]
word embed-fail
    ct-tb-n @
    let a n s in
        "[embed-unresolved] cannot embed '" tb-append tok @ tok-len @ tb-append "'" tb-append a n tb-append
        # (a token compile-time code took from the file: where it is there)
        # (the quote is before the token)
        tok @ 1 - dup ao-find if addr-place else drop 0 0 end
        let f:File p in
            f file @ == f 0 != and if
                dg-col p col-of ! dg-len tok-len @ 2 + ! dg-line f p file-line-of !
                s tb-take str-text 0 0 f f p file-line-of fail-at
            end
        end
        s tb-take str-text tok-fail
    end
end noreturn

# The open file's bytes, a NUL after them.
[* | fd:int] -> [*, addr:ptr | n:int]
word embed-read
    dup statbuf syscall.fstat drop
    statbuf Stat.mode@ 0xf000 band
    let fd kind in
        kind 0x4000 == if fd syscall.close drop ": it is a directory" embed-fail end
        kind 0x8000 != if fd syscall.close drop ": it is not a regular file" embed-fail end
        statbuf Stat.size@
        let size in
            size 1 + ct-alloc 0
            let buf got in
                while got size < do
                    fd buf got + size got - syscall.read
                    dup 1 < if drop fd syscall.close drop ": it cannot be read" embed-fail end
                    got+!
                end
                fd syscall.close drop
                buf size + 0 u8!
                buf size
            end
        end
    end
end

# `embed NAME "path"`: a word leaving the address and the length of the
# file's bytes, which are in the program's read-only data (put-embeds). The
# word is made as text, `inline word NAME LITERAL end`, the literal standing
# for the file (embed-lit).
[*] -> [*]
word compile-embed
    token
    tok-len @ 0 == if '"' else tok @ u8@ end '"' == if
        "[parser-directive-invalid] 'embed' needs a name and a path: embed NAME \"path\"" fail-dsp
    end
    '.' name? tok @ tok-len @ ":" has-text? or aliased-name? or not if
        ct-tb-n @
        let s in
            "[parser-directive-invalid] invalid embed name '" tb-append tok @ tok-len @ tb-append "'" tb-append
            s tb-take str-text tok-fail
        end
    end
    gen-place
    tok @ tok-len @ tok-line @
    token
    tok-len @ 3 < or-if tok @ u8@ '"' != end if
        "[parser-directive-invalid] 'embed' needs a path after the name, a string literal: embed NAME \"path\"" fail-dsp
    end
    tok tok @ 1 + ! tok-len tok-len @ 2 - !
    let na nn nl in
        find-import
        # (find-import passes over the importing file itself)
        dup 0 < if 2drop drop file @ File.path@ file @ File.path@ file @ File.path_len@ dir-length open-at end
        dup 0 < if
            2drop drop
            # (its place next to the file: watched until it is there)
            tok @ u8@ '/' == if tok @ tok-len @ else file @ File.path@ file @ File.path@ file @ File.path_len@ dir-length open-at drop end
            embed-abs embed-watched
            ct-tb-n @
            let s in tb-tried s tb-take str-text embed-fail end
        end
        let pa pn fd in
            pa pn embed-abs dup embed-watched
            fd embed-read
            rot embed-add
        end
        pool-free @
        let k start in
            "inline word " pool-str na nn pool-str " \"\\" pool-str 1 pool-byte k pool-dec "\" end\n" pool-str
            gen-at GenAt.at@ if gen-at start GenAt.start! gen-at pool-free @ GenAt.end! end
            start pool-free @ push-input
        end
    end
end

# The embedded files the code names (used: str-used's, 0 all), in the
# read-only data: `incbin` of the file, a NUL after it.
[* | used:ptr] -> [*]
word put-embeds
    embeds @ 0
    let used r:Embed some in
        while r do
            r.label@ and-if used if used r.label@ 1 - + u8@ else 1 end end if
                some 0 == if "section .rodata" say 1 some! end
                "S" put r.label@ 1 - put-dec ":" say
                r.len@ if
                    r.path@ str-text
                    let p n in
                        p n "\"" has-text? p n "\n" has-text? or if
                            "    db " put r.at@ r.len@ put-embed-bytes
                        else
                            "    incbin \"" put p n put "\", 0, " put r.len@ put-dec
                            # (the file's bytes told in the assembly's text: a
                            # change of them alone is one of it)
                            " ; " put 0xcbf29ce484222325 r.at@ r.len@ fnv-bytes put-hex nl
                        end
                    end
                end
                "    db 0" say
            end
            r.prev@ r!
        end
    end
end

# The bytes of a db, a line's end after them.
[*, addr:ptr | n:int] -> [*]
word put-embed-bytes
    let a n in
        n for
            a n + r@ - u8@ put-dec
            r@ 1 > if ", " put end
        end
        nl
    end
end

[*] -> [*]
word compile-const
    ds-kw tok @ !
    token
    tok-len @ 0 == if
        "[definition-const-invalid] 'const' needs a name and a value: const NAME value" fail-dsp
    end
    '.' name? tok @ tok-len @ ":" has-text? or aliased-name? or not if
        ct-tb-n @
        let s in
            "[definition-const-invalid] invalid const name '" tb-append tok @ tok-len @ tb-append "'" tb-append
            s tb-take str-text fail-dsp
        end
    end
    prio-set @ tok @ tok-len @ find-name 0 != or
    add-word
    token
    tok-len @ 0 == if
        "[definition-const-invalid] 'const' needs a name and a value: const NAME value" fail-dsp
    end
    let known e in
        # (a value of one token, not a form's keyword)
        tok @ tok-len @
        let va vn in
            va vn "`" s= va vn ";" s= or va vn "[" s= or va vn "]" s= or
            va vn "word" s= or va vn "end" s= or va vn ":asm" s= or va vn ":py" s= or
            va vn "extern" s= or va vn "priority" s= or va vn "ret" s= or va vn "{" s= or
            va vn "import" s= or va vn "const" s= or va vn "callback" s= or if
                ct-tb-n @
                let s in
                    "[definition-const-invalid] const '" tb-append e Entry.name@ e Entry.name_len@ tb-append
                    "' needs a single-token value, got '" tb-append va vn tb-append "'" tb-append
                    s tb-take str-text fail-dsp
                end
            end
        end
        e ds-kw @ tok @ tok-len @ + ds-note
        e 1 Entry.kind!
        e tok @ Entry.body!
        e tok-len @ Entry.body_n!
        # (the value's place: its file, line above bit 47)
        e tok-line @ 47 shl file @ bor Entry.body_x!
        # (registered at its first use; at once with a priority or when its
        # name has a definition: an earlier const of it first)
        e const-before or-if known end
        if
            e const-before dup if const-announce else drop end
            e Entry.flags.addr dup @ 0x40000 bor !
            e publish
        else
            pub-quiet 1 !
            e publish
        end
        ce-from @ if e ce-const end
        ks-n @ if e ks-const end
    end
end

# entry, or 0: an earlier const of its name, not registered yet.
[* | entry:Entry] -> [* | entry:Entry]
word const-before
    dup Entry.name@ over Entry.name_len@ bucket @ 0
    let e:Entry p:Entry found in
        while p 0 != do
            p e != p.name@ p.name_len@ e.name@ e.name_len@ s= and
            p.kind@ 1 == and p.flags@ 0x40000 band 0 == and if
                p found!
            end
            p.next@ p!
        end
        found
    end
end

# The body is compiled here as a word's, for the calls before its
# definition (which word a call means is known once the whole program is
# read); each call after it compiles the body again.
[*] -> [*]
word compile-inline
    tok @ tok-line @ cur @ src-end @ lineno @ mdepth @ token
    let wa wl c0 e0 l0 d0 in
        # (as compile-word's, at the `word` after `inline`)
        tok-len @ 0 == if
            ct-tb-n @
            let s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append
                wl tb-dec ":" tb-append wa col-of tb-dec
                dg-col wa col-of ! dg-len 4 ! dg-line wl !
                s tb-take str-text 0 0 file @ wl fail-at
            end
        end
        "import" tok= tok-line @ wl > and tok @ first-on-line? and if
            ct-tb-n @
            let s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append
                wl tb-dec ":" tb-append wa col-of tb-dec
                " (an import line follows it)" tb-append
                cur c0 ! src-end e0 ! lineno l0 ! mdepth d0 !
                dg-col wa col-of ! dg-len 4 ! dg-line wl !
                s tb-take str-text 0 0 file @ wl fail-at
            end
        end
    end
    callable-name
    wordno nwords @ !
    # (the definition a modifier after it (immediate, compile-only,
    # noinline, noreturn, ...) applies to, as a word's)
    last-on on @ !
    last-nrefs nrefs @ !
    add-word last-entry over ! last-def over !
    # (a struct's word is not inline)
    gen-at GenAt.at@ and-if tok @ gen-at GenAt.start@ >= tok @ gen-at GenAt.end@ < and end if
        dup Entry.flags.addr dup @ 0x800000 bor !
    end
    dup "regular" publish-def
    dup ct-record
    let e in
        pres @ if
            e e Entry.flags@ 512 bor Entry.flags!
            pres 0 !
        end
        e 2 Entry.kind!
        e cur @ Entry.body!
        e lineno @ Entry.body_n!
        e file @ Entry.body_x!
        e put-def-label
        li-enter wdepth 0 ! floor 0 ! lab-n 0 ! lab-floor 0 ! lab-x 0 ! lst-n 0 !
        defining e !
        cur-def @
        cur-def e !
        elif-hint 0 !
        # (runtime code: a compile-only word it uses is an error where a
        # word the program runs copies it, see check-taints)
        in-rword @ ct-taint @ in-rword 1 ! ct-taint 0 !
        e lg-begin
        0 block-body expect-end
        e swap lg-end
        ct-taint @ if
            taints e dict - Entry.size / Taint.[]
            let t:Taint in
                taint-name @ t.name! taint-len @ t.name_len! taint-file @ t.file!
                taint-line @ t.line! taint-col @ t.col! 1 t.has! taint-via @ t.via!
            end
        end
        ct-taint swap ! in-rword swap !
        cur-def swap !
        e lab-check
        e Entry.ct@ cur @ CtBody.until!
        defining 0 !
        rc-st? if 15 0 0 rc-put else "    ret" say end
        li-leave
        rc-end
        "regular" wce-n swap ! wce-a swap !
        e 0 pv-form
        e publish
    end
end

# Only blanks before it on its line.
[* | addr:ptr] -> [* | bool]
word first-on-line?
    begin
        dup file @ File.start@ <= if
            drop 1 ret
        end
        dup 1 - u8@
        dup is? ['\n' | 0] if
            2drop 1 ret
        end
        is? [' ' | '\t'] not if
            drop 0 ret
        end
        1 -
    again
end

# The token as a label of the definition (of an inline word's
# expansion: one of its own).
[*] -> [*]
word put-user-label
    lab-x @ if
        "L_X" put lab-x @ put-dec
    else
        "L_" put wordno @ put-dec
    end
    "_" put tok @ tok-len @ put-mangled
end

# A plain build's label for the token's label name (its ops').
[*] -> [* | label:int]
word user-label-num
    ct-tb-n @
    let s in
        lab-x @ if "L_X" tb-append lab-x @ tb-dec else "L_" tb-append wordno @ tb-dec end
        "_" tb-append
        tok @ tok-len @
        let a n in
            n 0 == if
                'a' tb-byte
            else
                a u8@ is? ['0'..'9'] if '_' tb-byte end
                n for
                    a n + r@ - u8@
                    let c in
                        c is_alnum? c '_' == or if
                            c tb-byte
                        else
                            '_' tb-byte c 4 shr hex_char tb-byte c 15 band hex_char tb-byte
                        end
                    end
                end
            end
        end
        s tb-take str-text tok @ tok-len @ ct-str str-text cl-num-as
    end
end

# The token, a label's name or a goto's (a label once in the
# definition).
[* | goto?:bool] -> [*]
word lab-note
    let g in
        tok-len @ 0 == if
            g if
                "[parser-label-invalid] label name missing after 'goto'" fail
            end
            "[parser-label-invalid] label name missing after 'label'" fail
        end
        tok @ tok-len @ ident-text? not if
            ct-tb-n @
            let s in
                "[parser-label-invalid] invalid label name '" tb-append tok @ tok-len @ tb-append "'" tb-append
                s tb-take str-text fail-tok
            end
        end
        g not if
            lab-n @ lab-floor @ - for
                labs lab-n @ r@ - GotoLabel.[]
                let l:GotoLabel in
                    l.goto@ 0 == l.name@ l.name_len@ tok @ tok-len @ s= and if
                        ct-tb-n @
                        let s in
                            "[parser-label-invalid] duplicate label '" tb-append tok @ tok-len @ tb-append
                            "' in definition '" tb-append cur-def @ Entry.name@ cur-def @ Entry.name_len@ tb-append "'" tb-append
                            s tb-take str-text fail-tok
                        end
                    end
                end
            end
        end
        labs lab-n @ GotoLabel.[]
        dup g GotoLabel.goto! dup tok @ GotoLabel.name! dup tok-len @ GotoLabel.name_len! tok-line @ GotoLabel.line!
        lab-n lab-n @ 1 + !
    end
end

# (fails) a goto of the definition without its label.
[* | entry:Entry] -> [*]
word lab-check
    let e:Entry in
        lab-n @ lab-floor @ - for
            labs lab-n @ r@ - GotoLabel.[]
            let g:GotoLabel in
                g.goto@ 1 == if
                    0
                    lab-n @ lab-floor @ - for
                        labs lab-n @ r@ - GotoLabel.[]
                        let l:GotoLabel in
                            l.goto@ 0 == l.name@ l.name_len@ g.name@ g.name_len@ s= and or
                        end
                    end
                    not if
                        ct-tb-n @
                        let s in
                            "[parser-label-invalid] 'goto " tb-append g.name@ g.name_len@ tb-append
                            "' in '" tb-append e.name@ e.name_len@ tb-append "' has no 'label " tb-append
                            g.name@ g.name_len@ tb-append "' in the definition" tb-append
                            s tb-take str-text fail-here
                        end
                    end
                end
            end
        end
    end
end

# A struct in a definition: read, then the error of the definitions it makes
# there.
[*] -> [*]
word struct-in-def
    peek-token nip 0 == if
        "[parser-struct-invalid] struct name missing after 'struct'" fail
    end
    token
    struct-name tok @ ! struct-name-len tok-len @ ! sr-begin
    tok @ tok-len @ tok-line @ tok-column 0
    let na nn nl nc off in
        begin
            token
            tok-len @ 0 == if
                "[parser-struct-invalid] unterminated struct definition (missing 'end')" fail-at-dsp
            end
            "end" tok= if
                break
            end
            "field" tok= not if
                ct-tb-n @
                let s in
                    "[parser-struct-invalid] expected 'field' or 'end' in struct '" tb-append na nn tb-append
                    "' definition" tb-append
                    s tb-take str-text fail
                end
            end
            peek-token nip 0 == if
                "[parser-struct-invalid] field name missing in struct definition" fail
            end
            token
            off field-read off!
        again
        # (its words' definitions, at its name)
        tok na ! tok-len nn ! tok-line nl !
        # (the recovery from the error reads on at the words of its fields, at
        # the top level: they are made, and the definition's end has nothing
        # to close)
        sf-n @ sf-first @ > if
            # (the error's notes the parser's now, not those of the text
            # read next)
            context-notes nt-pre nt-n @ ! dg-noctx 1 !
            gen-place
            pool-free @
            let start in
                gen-fields
                gen-at start GenAt.start! gen-at pool-free @ GenAt.end!
                start pool-free @ push-input
            end
        end
        dg-col nc ! dg-len nn ! dg-line nl !
        wtop-use 1 !
        "struct" nested-def-error
    end
end

# A cstruct (0) or a cunion (1) in a definition: read (its words' definitions
# read next, at the top level, as the recovery from the error reads on), then
# the error of the definitions it makes there, at its name.
[* | union:bool] -> [*]
word cstruct-in-def
    lex-keep
    let u st in
        # (the name's place: the token after the keyword)
        token
        tok @ tok-len @ tok-line @ tok-column
        st lex-back
        let na nn nl nc in
            u 2 bor compile-cstruct
            tok na ! tok-len nn ! tok-line nl !
            dg-col nc ! dg-len nn ! dg-line nl !
            wtop-use 1 !
            u if "cunion" else "cstruct" end nested-def-error
        end
    end
end

# A definition in a definition (word, or a struct, cstruct or cunion,
# whose words are definitions): an error, naming the form.
[*, addr:ptr | n:int] -> [*]
word nested-def-error
    hab-end-fail
    ct-tb-n @ cur-def @
    let fa fn s d in
        "[parser-nested-definition] '" tb-append fa fn tb-append "' inside the definition of '" tb-append
        d Entry.name@ d Entry.name_len@ tb-append
        "': nested definitions are not supported" tb-append
        cur-mac-n @ 0 == if
            "; is an 'end' missing before it, to close '" tb-append d Entry.name@ d Entry.name_len@ tb-append "'?" tb-append
            elif-help
        end
        s tb-take str-text dg-col @ if 0 0 file @ tok-line @ fail-at else fail end
    end
end

# A const in a definition or a macro's body: an error, at the const.
[*] -> [*]
word const-in-def
    "[definition-const-invalid] 'const' must be a top-level form" fail
end

# A form of the top level read in a definition (which reads them anywhere): an
# error, after the form is read.
[*] -> [* | bool]
word body-form?
    # (most names begin with none of these)
    tok @ u8@ is? ['s' | 'c' | 'i' | 'w' | 'm' | ':'] not if 0 ret end
    # (a word of its name defined: a struct, cstruct or cunion is a call of
    # it)
    "struct" tok= "cstruct" tok= or "cunion" tok= or if
        find-word if 0 ret end
    end
    # (inline word, inline :asm: read on, the error the definition's)
    "inline" tok= if
        "inline" mw-find mw-inline-of
        # (a nested word's error at its word)
        "word" tok= if dg-col tok-column ! dg-len tok-len @ ! dg-line tok-line @ ! end
    end
    "struct" tok= if
        struct-in-def
    end
    "cstruct" tok= if 0 cstruct-in-def end
    "cunion" tok= if 1 cstruct-in-def end
    "word" tok= if
        peek-token nip 0 == if
            ct-tb-n @
            let s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append tb-tok-at
                s tb-take str-text fail
            end
        end
        "word" nested-def-error
    end
    "macro" tok= if
        "[macro-signature-invalid] macro definitions must be top-level forms" fail
    end
    ":py" tok= if
        ct-tb-n @
        let s in
            "[parser-py-invalid] `:py` definitions are not part of L2 at " tb-append tb-tok-at
            ": write the word in L2 (compile-only words, macros and the compile-time API)" tb-append
            s tb-take str-text fail
        end
    end
    "callback" tok= ":asm" tok= or if
        tok @ tok-len @ tok-line @ tok-column
        let ta tn tl tc in
            "callback" tok= if cb-only 1 ! compile-callback cb-only 0 ! else compile-asm end
            dg-col tc ! dg-len tn ! dg-line tl !
            ta tn "callback" s= if
                "[parser-extern-invalid] callback declarations must be top-level forms" 0 0 file @ tl fail-at
            end
            "[parser-asm-invalid] asm definitions must be top-level forms" 0 0 file @ tl fail-at
        end
    end
    0
end

# The same name, case and _ against - ignored.
[*, addr:ptr, n:int, addr2:ptr | n2:int] -> [* | bool]
word effect=
    let a n b m in
        n m != if
            0 ret
        end
        0
        let i in
            while i n < do
                a i + u8@ char_lower dup '_' == if drop '-' end
                b i + u8@ != if
                    0 ret
                end
                1 i+!
            end
        end
        1
    end
end
