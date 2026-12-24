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
    field body ptr          # its token, a const's or a macro's text, an extern's signature
    field body_n int        # the text's length, or the token's line
    field body_x int        # a macro's parameters, or the token's file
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
    field a int             # its value, or its name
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
