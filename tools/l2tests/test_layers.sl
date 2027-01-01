# The compiler's layers.  selfhost/l2s.sl imports its files under a heading for each layer,
# the lowest first ("# ==== Reading: ..."); a file that one of those imports is in its
# layer, and l2s.sl's own words are above them all.  A file uses only what its own layer
# and those below it define.  What still goes up is listed here, with why.
#
#   selfhost/l2s tools/l2tests/test_layers.sl -o build/l2tests/test_layers
#   build/l2tests/test_layers

import ./support.sl
import smap.sl
import scan.sl
import strbuf.sl
import dyn_arr.sl
import lang/foreach.sl

# A file and the names of higher layers it may use.  Before adding one: a word that is only
# in the wrong file is moved to the layer that uses it.
const GOES_UP "
# Memory and lists are the lowest there is, and an error in them is told as all others are:
# at the place being read.
l2s_values.sl: fail-tok ct-memory-hit
# The memory at the end of a program's imports is kept for the next compile: the parts of it
# shared and the output told again belong to that.
l2s_base.sl: pi-touch told-again
# Compile-time code runs while the source is read, and an :asm word of it is machine code:
# the own assembler makes it, one word at a time.
l2s_ct_native.sl: oa-resolver oa-free oa-flat
l2s_ctrun.sl: oa-resolver oa-free oa-flat oa-why oa-sym-look oa-addr
l2s_defs.sl: oa-resolver oa-free oa-flat
# What a piece of code takes and leaves is asked while the source is read: of a defer's body,
# of tokens (ct-def-tokens-effect), of a word that is found by its effect, of an :asm word
# a float may be given to.
l2s_blocks.sl: fx-follow-ops
l2s_follow.sl: fx-effect-of
l2s_meta.sl: fx-effect-of fx-follow-ops fx-found
# A type in an effect that there is none of: a warning of the check of types, which has the
# others of that effect too.
l2s_kinds.sl: kw-unknown-kind
l2s_effect.sl: kw-unknown-kind
# -O3 makes its form from the operations, which do not keep the text of a C function's call
# nor where a word's label was written: both are noted as they are made.
l2s_blocks.sl: ssa-ext-note
l2s_words.sl: ssa-chk-enter
# What the C functions of a library take and give (ct-program-c-functions) the file that makes them tells.
l2s_events.sl: b-program-c-functions
# `pragma flags` in the source gives the options of the command line.
l2s_modifiers.sl: long-option? long-value value-option?
"

# A file of the compiler (or a list's line: a name one of them uses).
struct Source
    field name str
    field text str
    field layer int         # from 1; 0: it has none
end

global sources              # the files, a list of Source
global source-of            # a file's Source by its name
global layer-names          # the headings of l2s.sl, and one for its own words
global owner-of             # the Source that defines a name, by the name
global asm-names            # the same by the name's form in a label, a_b for a-b
global ups                  # the uses that go up, "FILE: NAME"
global up-list              # the same in their order
global up-where             # and where: the first place

# The Source of that name (made when there is none yet).
[* | name:str] -> [* | s:Source]
word source-named
    let n:str in
        source-of @ n smap_find if ret end drop
        Source.size alloc let s:Source in
            n s.name!  "selfhost/" n str_cat root-path file_read ignore s.text!  0 s.layer!
            source-of @ n s smap_set drop
            sources @ s da_push sources!
            s
        end
    end
end

# The file an import line names.
[* | line:str] -> [* | name:str]
word imported scan_word 2swap 2drop scan_word 2drop end

# The files a file imports are in its layer.
[* | of:Source] -> [*]
word layer-of-imports
    let of:Source in
        of.text@ lines foreach let l:str in
            l "import l2s_" starts_with? if
                l imported source-named let s:Source in
                    s.layer@ 0 == if of.layer@ s.layer! s layer-of-imports end
                end
            end
        end end
    end
end

# l2s.sl's headings and its imports read: each file's layer.
[*] -> [*]
word read-layers
    64 smap_new source-of!  16 da_new as List(Source) sources!  strlist_new layer-names!
    "l2s.sl" source-named let top:Source in
        0 let layer in
            top.text@ lines foreach let l:str in
                l "# ==== " starts_with? if
                    1 layer+!
                    layer-names @ l 2 scan_skip scan_space ':' str_cut drop 2drop strlist_push layer-names!
                elif l "import l2s_" starts_with? if
                    l imported source-named let s:Source in
                        layer s.layer! s layer-of-imports
                    end
                end
            end end
            layer-names @ "l2s.sl's own words" strlist_push layer-names!
            layer 1 + top.layer!
        end
    end
end

# ---- The source, token by token

# The length of the token the text starts with: a string, a character, or what is up to the
# next blank.
[* | s:str] -> [* | len:int]
word token-length
    let s:str in
        1 s.ptr u8@ let i q in
            q '"' == if
                while i s.len < and-if s.ptr i + u8@ '"' != end do
                    s.ptr i + u8@ '\\' == if 2 else 1 end i+!
                end
                i 1 + s.len min ret
            end
            # (an apostrophe in the comments of an :asm body is none)
            q '\'' == s.len 3 > and if
                s.ptr 1 + u8@ '\\' == if 3 else 2 end let k in
                    while k 8 < k s.len < and and-if s.ptr k + u8@ '\'' != end do 1 k+! end
                    k s.len < and-if s.ptr k + u8@ '\'' == end if k 1 + ret end
                end
            end
            while i s.len < and-if s.ptr i + u8@ ' ' > end do 1 i+! end
            i
        end
    end
end

# The next token and what follows it ("" at the end); comments are passed over.
[* | s:str] -> [*, token:str | rest:str]
word next-token
    let s:str in
        while 1 do
            s scan_space s!
            s.len 0 == if s s ret end
            s.ptr u8@ '#' == if s scan_line s! 2drop continue end
            s token-length let n in s.ptr n  s.ptr n + s.len n - end
            ret
        end
        s s
    end
end

# The text without that byte at its start.
[*, s:str | byte:int] -> [* | s:str]
word without-first let s:str b in s.len and-if s.ptr u8@ b == end if s.ptr 1 + s.len 1 - else s end end end

# The text without the bytes at its end that are among those.
[*, s:str | bytes:str] -> [* | s:str]
word without-last
    let s:str of:str in
        while s.len and-if of s.ptr s.len + 1 - u8@ index_of_byte 0 >= end do s.ptr s.len 1 - s! end
        s
    end
end

# The word that starts a definition, after which its name comes.
[* | token:str] -> [* | bool]
word defines?
    match
        ["word" | ":asm" | "var" | "global" | "sized_global" | "table" | "table-at" | "struct"
            | "cstruct" | "cunion" | "const" | "enum" | "kind" | "macro" | "embed"] => 1
        [_] => 0
    end
end

# ---- A definition

global body                 # the tokens of the one being read, from its effect on
global body-name            # its name (no length: not read yet)
global body-name-len
global locals               # the names its lets and loops bind

# The name as the program's words are found by: `&NAME`, `NAME@`, `NAME!`, NAME.FIELD@ are
# uses of NAME.
[* | token:str] -> [* | name:str]
word bare-name '&' without-first "@!" without-last end

# The names after the let, for, with or foreach at i, up to its `in` (none: not that form).
[* | i:int] -> [*]
word note-locals
    body @ strlist_len let from n in
        from 1 + let i in
            while i n < and-if i from - 60 < end and-if body @ i strlist_get "in" streq not end do
                body @ i strlist_get match
                    ["let" | "for" | "while" | "if" | "end" | "do"] => ret
                    [_] => 0
                end drop
                1 i+!
            end
            i n < if
                i from 1 + - for k in
                    locals @ body @ from 1 + k + strlist_get ':' str_cut drop 2drop 1 smap_set drop
                end
            end
        end
    end
end

# A name used by the definition being read, of that file: noted when it goes up.
[*, of:Source, name:str | owners:any] -> [* | known:bool]
word note-use
    let of:Source n:str owners in
        owners n smap_find not if drop 0 ret end
        let by:Source in
            by.layer@ of.layer@ > and-if locals @ n smap_contains? not end if
                of.name@ ": " str_cat n str_cat let key:str in
                    ups @ key smap_contains? not if
                        ups @ key 1 smap_set drop
                        up-list @ key strlist_push up-list!
                        up-where @ "  in " body-name @ body-name-len @ str_cat " (" str_cat layer-names @ of.layer@ 1 - strlist_get str_cat
                            "), defined in " str_cat by.name@ str_cat " (" str_cat
                            layer-names @ by.layer@ 1 - strlist_get str_cat ")" str_cat
                        strlist_push up-where!
                    end
                end
            end
        end
        1
    end
end

# The type a token gives a name or a cell: `let p:Point in`, `[*, e:Entry | ok:bool]`.
[*, of:Source | token:str] -> [*]
word note-type
    let of:Source t:str in
        t "[]|,()*" without-last ':' str_cut let a:str b:str found in
            found if b else a '[' without-first '(' without-first end let n:str in
                n.len if of n owner-of @ note-use drop end
            end
        end
    end
end

# The definition read is done: what it uses is looked up.
[* | of:Source] -> [*]
word note-uses
    let of:Source in
        32 smap_new_borrowed locals!
        body @ strlist_len let n in
            n for i in
                body @ i strlist_get match
                    ["let" | "for" | "with" | "foreach"] => i note-locals
                    [_] => 0 drop
                end
            end
            n for i in
                body @ i strlist_get '`' without-first let t:str in
                    t.len 0 == if continue end
                    t.ptr u8@ is? ['"' | '\''] if continue end
                    # (a field's own name)
                    i and-if body @ i 1 - strlist_get "field" streq end if continue end
                    of t owner-of @ note-use if continue end
                    of t bare-name owner-of @ note-use if continue end
                    t '&' without-first '.' str_cut let head:str tail:str found in
                        found and-if of head owner-of @ note-use end if continue end
                    end
                    of t note-type
                    # (a variable in an :asm body: [rel v_NAME])
                    t "v_" index_of let at in
                        at 0 >= if
                            of  t.ptr at + 2 + t.len at - 2 -  "]," without-last  asm-names @ note-use drop
                        end
                    end
                end
            end
        end
        locals @ smap_free
        body @ da_clear body!
        0 body-name-len!
    end
end

# ---- A file

# A definition noted: who defines a name (in an ifdef's two ways: the first).
[*, of:Source | name:str] -> [*]
word note-definition
    let of:Source n:str in
        owner-of @ n smap_contains? if ret end
        owner-of @ n of smap_set drop
        asm-names @ n "-" "_" replace of smap_set drop
    end
end

# What is there stands first on its line (which does not begin with it).
[* | at:ptr] -> [* | bool]
word line-start? 1 - while dup u8@ is? [' ' | '\t'] do 1 - end u8@ '\n' == end

# The file's definitions, each with its tokens.  noting: only their names are kept, for the
# files that use them.
[*, of:Source | noting:bool] -> [*]
word read-file
    let of:Source noting in
        of.text@ 0 0 let rest:str top named in
            strlist_new body!  0 body-name-len!
            while 1 do
                rest next-token rest! let t:str in
                    t.len 0 == if break end
                    # (a form begins at its line's start; `inline word NAME` too)
                    t.ptr of.text@ drop == or-if t.ptr 1 - u8@ '\n' == end if
                        1 top! 0 named!
                        t.ptr u8@ '[' == if noting not if of note-uses end end
                    elif top and-if t.ptr line-start? end if 0 top! end
                    top named not and and-if t defines? end if
                        1 named!
                        rest next-token 2drop let n:str in
                            noting if
                                of n note-definition
                            else
                                body-name-len @ if of note-uses end
                                n body-name-len! body-name!
                            end
                        end
                    end
                    noting not if body @ t strlist_push body! end
                end
            end
            noting not if of note-uses end
            body @ strlist_free
        end
    end
end

# ---- The test

# The list's entries, "FILE: NAME".
[*] -> [* | own entries:List(str)]
word listed
    strlist_new let out_ in
        GOES_UP lines foreach let l:str in
            l.len and-if l.ptr u8@ '#' != end if
                l scan_word let file:str names:str in
                    names split_ws foreach let n:str in
                        out_ file " " str_cat n str_cat strlist_push out_!
                    end end
                end
            end
        end end
        out_
    end
end

# All of it read, once.
[*] -> [*]
word read-compiler
    sources @ if ret end
    read-layers
    16384 smap_new owner-of!  16384 smap_new asm-names!  64 smap_new ups!
    strlist_new up-list!  strlist_new up-where!
    sources @ as List(Source) foreach let s:Source in s 1 read-file end end
    sources @ as List(Source) foreach let s:Source in s 0 read-file end end
end

test "every file of the compiler is in a layer"
    read-layers
    64 strbuf_new let told in
        "selfhost" root-path listdir ignore let d in
            d dl_len for i in
                d i dl_name let n:str in
                    # (l2s_min.sl is a compiler of its own)
                    n "l2s_" starts_with? n ".sl" ends_with? and n "l2s_min.sl" streq not and if
                        source-of @ n smap_find if Source.layer@ end 0 == if
                            told n strbuf_append " is under none of l2s.sl's headings\n" strbuf_append drop
                        end
                    end
                end
            end
        end
        told strbuf_detach "" assert-str=
    end
end

test "a file uses its own layer and those below it"
    read-compiler
    listed 64 strbuf_new let of told in
        up-list @ as List(str) foreach i in let u:str in
            of u strlist_contains? not if
                told u strbuf_append up-where @ i strlist_get strbuf_append "\n" strbuf_append drop
            end
        end end
        told strbuf_detach "" assert-str=
    end
end

test "the list has nothing that is not needed any more"
    read-compiler
    64 strbuf_new let told in
        listed foreach let e:str in
            ups @ e smap_contains? not if told e strbuf_append " goes up no more\n" strbuf_append drop end
        end end
        told strbuf_detach "" assert-str=
    end
end
