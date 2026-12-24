# The records more than one part of the compiler reads.

# A definition (dict, see Words in l2s.sl).
struct Entry
    field name ptr
    field name_len int
    field asm ptr           # an :asm body to copy where it is called (0: none)
    field asm_len int
    field kind int          # 0 a word, 1 a const, 2 an inline word, 3 one being
                            # copied, 4 a const being read, 5 a macro, 6 a
                            # compile-time word, 7 an extern
    field body 8            # its token, a const's or a macro's text, an extern's signature
    field body_n 8          # the text's length, or the token's line
    field body_x 8          # a macro's parameters, or the token's file
    field next Entry*       # the next one of its hash chain
    field prio int          # its priority
    field seen int          # it is the definition of its name that is seen
    field label int         # the place of its label in the output (-1: none)
    field before int        # how many definitions of its name came before it
    field ct ptr            # its body for compile-time code (0: none)
    field flags int         # 1 immediate, 2 a macro of code, 4 compile-only, ...
    field asmtext ptr       # an :asm word's body, a string's record (0: none)
end

# What the table of definitions holds of an entry (lw-tab, see Lints).
struct Def
    field at ptr            # the keyword starting it
    field file File*
    field ops LogOp*        # its ops' first and end, in the log
    field ops_end LogOp*
    field line int
    field logged int        # its ops are logged
    field intext int        # its keyword is in its file's text
    field shown ptr         # where it is reported: the keyword, or for the words
                            # of a struct the struct's name
end

# An op of a definition as it was read (lg-buf, see Lints).
struct LogOp
    field kind int          # 0 another, 1 an integer literal, 2 a string literal,
                            # 3 a word, 4 a branch taken on 0, 5 a jump, 6 a
                            # label, 7 a for's start, 8 its end, 9 ret, 10 a
                            # match's choice of clause, 11 a clause's end, 12 a
                            # word's address, 16 a float literal
    field a 8               # its value, or its name
    field n int             # the name's length
    field line int
    field col int
    field file File*
end

# A file read (files).
struct File
    field path ptr
    field path_len int
    field dev int
    field ino int
    field end ptr           # its text's end
    field start ptr         # and start
    field alias ptr         # the name it is imported as
    field alias_len int
end

# A word used before its definition (refs), and other checks left to the end.
struct Ref
    field name ptr
    field name_len int
    field file File*
    field line int
    field col int
    field by Entry*         # the definition it is in
    field why int           # 0 a word used before its definition, 3 an op of no code,
                            # 4 a runtime-only word called at compile time
    field data ptr
end

# A struct, cstruct or cunion read (sr-tab, its id its number there; see
# l2s_structs.sl).
struct StructRec
    field name ptr
    field name_len int
    field bytes int         # its size
    field align int
    field form int          # 0 struct, 1 cstruct, 2 cunion, 3 of ct-struct-record
    field first int         # its first field (an id)
    field count int         # how many it has
    field prev int          # the struct before it in its hash chain (an id + 1)
    field file File*        # its name's place
    field line int
    field letname int       # a let name has its kind
    field at ptr            # where its words are made: its name, or the token
                            # ct-struct-record ran at
end

# A field (sf-tab, its id its number there), a struct's one after the other.
struct FieldRec
    field name ptr
    field name_len int
    field off int
    field bytes int         # the size of one element
    field access int        # how one is read and written (see field-width; 0: only
                            # its address)
    field count int         # how many there are (-1: it is no array)
    field struct int        # the struct it is (an id + 1; 0: none)
    field type ptr          # its type as it is written
    field type_len int
    field file File*        # the file its type is read in
    field lazy int          # none of its words are made with the struct (all are
                            # when they are used)
end

# Where the words of text the compiler makes are told to be (gen-at).
struct GenAt
    field at ptr            # the token they are made for (0: none)
    field file File*
    field line int
    field start ptr         # the text
    field end ptr
end

# A text: a string's record, a name in a list of names.
struct Text
    field at ptr
    field len int
end

# A name and what it stands for (map-set's entries: cknown, tdefs, ce-names).
struct NameTo
    field name ptr
    field name_len int
    field to ptr
    field to_len int
end

# A kind (kd-tab, its id its number there; see l2s_kinds.sl).
struct Kind
    field name ptr
    field name_len int
    field form int          # 0 any, 1 integer-like (int, flag, byte), 2 ptr, 3 float,
                            # 4 distinct (its base's cells under a name of its own),
                            # 5 a pointer to what it names (a struct), 6 a tuple, 7 an
                            # enum (its parts 1: a C header's, which an int fits and
                            # which fits an int), 8 a set of bits, 9 another name of
                            # its base
    field base int          # an id
    field cells int
    field parts ptr         # a tuple's: ids, a cell each
    field struct int        # a struct's (its id + 1; 0: none)
    field next int          # the next kind of its hash chain (an id + 1)
end

# A word's signature, its cells' SigCells after it (the inputs', then the
# outputs').
struct Sig
    field ins int           # how many; bit 32: an extern of C's with `...`
    field outs int
end

struct SigCell
    field kind int          # a cell's (see KC-LIT)
    field like int          # the input whose kind an output without one has (a name
                            # on both sides; -1: none; -2: an extern's)
    field item ptr          # its item in the effect comment or the C declaration
    field item_len int
end

# An extern's signature (its entry's body), its parameters' type codes after
# it, a cell each.
struct ExternSig
    field result int        # its type's code (0: void)
    field count int         # the parameters
    field variadic int
    field bare int          # a call without a signature
end

# A file's module (ns-units).
struct Unit
    field dev int
    field ino int
    field path ptr
    field path_len int
    field alias ptr
    field alias_len int
    field text ptr          # the alias's string
    field text_len int
end

# What the stack check found of a definition (fx-tab, by entry).
struct FxRec
    field known int         # it was computed
    field kind int          # 0 none, 1 an effect, 2 it does not return
    field net int
    field needs int         # the cells it reads (-1: not known)
    field busy int          # it is being followed
    field inexact int
    field note ptr          # a string (0: none)
    field drops int         # how far below its start its lowest depth is
end

# An operand an :asm word declares (see ad-rec).
struct OperandIn
    field name ptr
    field name_len int
    field reg int           # its register
    field gen int           # the general one -O3's text uses
    field kind ptr          # its kind's text (0: none)
    field kind_len int
end

struct OperandOut
    field name ptr
    field name_len int
    field reg int
    field gen int
    field cell int          # the input it is kept in the cell of (-1: stored)
    field input int         # the input whose value it is (-1: a new one)
    field kind ptr
    field kind_len int
end

# A local of a with or let block being read (locals).
struct Local
    field name ptr
    field name_len int
    field depth int         # how many blocks were open, this one with them
    field cell int          # its frame's cell
    field flags int         # 0 a with name, 1 a let name, 2 a str's two cells
    field kind ptr          # its kind's name (0: none)
    field kind_len int
    field kind_id int       # and the kind (-1: none)
end

# A part of the text read that is an expansion's (xr-tab, numbered from 1).
struct Region
    field start ptr
    field end ptr
    field kind ptr          # "macro", "token-hook", a rule's stage
    field kind_len int
    field name ptr          # the macro's, the hook's, the rule's
    field name_len int
    field trig ptr          # the token that called it
    field trig_len int
    field entry Entry*      # the macro (0: a rule's or a hook's)
    field template 8        # its tokens' template: -1 each token's own (the token it
                            # was emitted as, or the text it was copied from), -2
                            # the text at copied, else the address read for all
    field parent Region*    # the region it is a part of (a macro's output a running
                            # macro's body added to its own; 0: none)
    field copied ptr
end

# An op of a definition's code (rc-ops, see Runtime bodies as ops).
struct CodeOp
    field kind int
    field x 8               # by kind
    field y 8
    field z 8
end

# A definition's (rc-rec, by entry).
struct CodeOps
    field at CodeOp*
    field count int
end

# ---- Compile-time values

# A value: its kind (0 an integer, 1 a string, 2 a list, 3 a token, 4 Syntax,
# 5 a source cursor, 7 nil, 8 a map, 9 a RewriteHandle, 10 a TokenHookHandle,
# 11 a DefinitionHandle) and its cell.
struct Value
    field kind int
    field payload 8
end

# A string's record, its bytes and a 0 after it.
struct StrRec
    field len int
end

struct List
    field count int
    field room int
    field items Value*
end

struct Map
    field keys List*
    field vals List*
    field index ptr         # by the keys' hashes (0: not made)
end

# A token as a value.
struct TokenValue
    field text StrRec*
    field line int
    field file File*
    field col int
    field at ptr            # where its text is
    field len int           # its length (0: it is nowhere)
    field origin ptr        # 0: from its text
    field place ptr         # the token of the input it was made at
end
