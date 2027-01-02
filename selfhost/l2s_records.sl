# The records more than one part of the compiler reads.

# A definition (dict, see Words in l2s.sl).
struct Entry
    field name ptr
    field name_len int
    field next Entry*       # the next one of its hash chain
    field seen int          # it is the definition of its name that is seen
    field asm ptr           # an :asm body to copy where it is called (0: none)
    field asm_len int
    field kind int          # 0 a word, 1 a const, 2 an inline word, 3 one being
                            # copied, 4 a const being read, 5 a macro, 6 a
                            # compile-time word, 7 an extern
    field body              # its token, a const's or a macro's text, an extern's signature
    field body_n            # the text's length, or the token's line
    field body_x            # a macro's parameters, or the token's file
    field prio int          # its priority
    field label int         # the place of its label in the output (-1: none)
    field before int        # how many definitions of its name came before it
    field ct CtBody*        # its body for compile-time code (0: none)
    field flags int         # 1 immediate, 2 a macro of code, 4 compile-only, ...
    field asmtext ptr       # an :asm word's body, a string's record (0: none)
end

const EF_THROWS 0x80000000000   # of Entry.flags: marked `throws`, or calls one that is
const EF_SAYS 0x40000000000     # a compile-time word that may put a call of one there
const EF_MUTE 0x20000000000     # one that does not (see dfr-says?)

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
    field effect ptr        # the Effect written above it (0: none)
    field allocator ptr     # the memory its `own` cells are of, and
    field known_as ptr      # the library's word it is as (its marks; strings' records)
end

# The code an item of an effect is.
struct GivenCode
    field item int              # where the item starts in the effect's form
    field text ptr              # and its own effect's form
    field text_len int
    field src ptr               # and as it is written, on one line
    field src_len int
    field next GivenCode*
end

# An output's `in NAME`: its memory lives in that input's.
struct LivesIn
    field item int              # where the output's item starts in the effect's form
    field name ptr
    field name_len int
    field next LivesIn*
end

# What fx-read found, by the definition's number modulo FX_MEMO: a check
# asks for a definition's effect at each call of it.
struct FxMemo
    # What it was read from.
    field entry Entry*
    field at ptr            # its keyword's place
    field file File*
    field intext int        # Def's
    field name ptr
    field decl ptr          # its operands' declaration
    field nkinds int        # the kinds, the modifiers and the units there are
    field nmods int
    field nunits int
    field free
    # The cells fx-read sets, by their names.
    field ok int
    field in int
    field out int
    field ina ptr
    field inn int
    field outa ptr
    field outn int
    field rok int
    field rkn int
    field rin int
    field rout int
    field rbt
    field rq
    field tna ptr
    field tnn int
    field txa ptr
    field txn int
    field kfile File*       # kd-file
end

# An effect written above a word (see l2s_effect.sl).
struct Effect
    field text ptr              # as it is written
    field text_len int
    field line int
    field file File*
    field form ptr              # as a comment has it (0: not read yet, see ef-ready)
    field form_len int
    field hash int              # its line's (ef-hash), when it is not read yet
    field codes GivenCode*
    field inside LivesIn*
    field needs int             # the cells it takes (0 when their number varies)
    field regs int              # an item names a register: an :asm word's operands
    field same EffectText*      # the types are built in, one cell each: what is known
                                # of all effects written so (0: nothing)
end

# What an effect on one line of a source was read as, for the next one written so.
struct EffectText
    field next EffectText*
    field hash int
    field text ptr              # the line from its bracket on
    field text_len int
    field names int             # ef-names at that time
    field form ptr              # and the rest as in Effect
    field form_len int
    field needs int
    field regs int
    field cells FxMemo*         # what fx-line-from finds in the form (0: not one of Effect.same's)
    field sig ptr               # the signature kf-build made of it (0: none yet)
    field sig_kinds int         # and kf-ino then
end

# An op of a definition as it was read (lg-buf, see Lints).
struct LogOp
    field kind int          # 0 another, 1 an integer literal, 2 a string literal,
                            # 3 a word, 4 a branch taken on 0, 5 a jump, 6 a
                            # label, 7 a for's start, 8 its end, 9 ret, 10 a
                            # match's choice of clause, 11 a clause's end, 12 a
                            # word's address, 16 a float literal, 17 a return with
                            # an error's start (a: its ErrorExit)
    field a                 # its value, or its name (a string: 1 for "")
    field n int             # the name's length
    field line int
    field col int
    field file File*
end

# A return with an error (see err-exit-note): what it does to the stack is known once
# the effects are.
struct ErrorExit
    field entry Entry*      # the definition it is in
    field seq int           # which of its own it is (from 0)
    field known bool        # the rest was found
    field drop int          # the cells under the error that go
    field zeros int         # and how many zeros come in their place
    field called bool       # code calls its routine, __err_exit_N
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

# The text of a file as it was read, before its names were changed (file-raws, as files).
struct FileRaw
    field start ptr         # 0: not kept
    field end ptr
    field seen ptr          # where the line asked for last is in it, and its number (0: none)
    field seen_line int
    field seen_len int      # how long it is
end

# A word used before its definition (refs), and other checks left to the end.
struct Ref
    field name ptr
    field name_len int
    field file File*
    field line int
    field col int
    field by Entry*         # the definition it is in
    field why int           # 0 a word used before its definition, 1 a const or macro a
                            # pointer names, 2 a compile-only word one names, 3 an
                            # op of no code, 4 a runtime-only word called at compile
                            # time, 5 and 6 a compile-only word's (taint-keep-refs)
    field data              # of why 3 the op's data (a string's record); of a word
                            # 1 when its address is taken (`&word`), no call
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
    field born int          # late-gen when it was made: no other struct has it
end

# A field (sf-tab, its id its number there), a struct's one after the other.
struct FieldRec
    field name ptr
    field name_len int
    field off int
    field bytes int         # the size of one element
    field access int        # how one is read and written (see field-width; 0: only
                            # its address, 9: by its kind's K@ and K!, two cells)
    field count int         # how many there are (-1: it is no array)
    field struct int        # the struct it is (an id + 1; 0: none)
    field type ptr          # its type as it is written
    field type_len int
    field file File*        # the file its type is read in
    field open int          # its length is open (field NAME TYPE ...): count is 0
    field lazy int          # none of its words are made with the struct (all are
                            # when they are used)
    field value ptr         # the value it has when none is given (`= VALUE`), as it is
    field value_len int     # written (0: none)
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

# The text's bytes.
[* | t:Text] -> [*, a:ptr | n:int]
inline word text-of dup Text.at@ swap Text.len@ end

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
    field parts ptr         # a tuple's: ids, a cell each; of a type with types in
                            # brackets those (a letter of an effect's: -it)
    field params int        # how many it takes in brackets (`type List(a) ptr`: 1)
    field args int          # how many it has (`List(int)`, its base List: 1)
    field open bool         # a letter is among them
    field struct int        # a struct's (its id + 1; 0: none)
    field access StrRec*    # the word ct-kind-fields gave it (0: none)
    field error int         # it says that something failed (`type Err int error`)
    field next int          # the next kind of its hash chain (an id + 1)
end

# A word's signature, its cells' SigCells after it (the inputs', then the
# outputs').
struct Sig
    field ins int           # how many; bit 32: an extern of C's with `...`, bit
                            # 33: a word's whose effect varies (these are the
                            # ones after its `...`), 35: a `q( )`'s, as who
                            # takes it says (SIG-QUOTE), from bit 40 on a rule of
                            # kf-rule's it has besides
    field outs int
    field shared bool       # an effect's (EffectText.sig): kept
    field open bool         # a cell's type has a letter in its brackets (`List(a)`)
end

struct SigCell
    field kind int          # a cell's (see KC-LIT)
    field like int          # the input whose kind an output without one has (a name
                            # on both sides; -1: none; -2: an extern's)
    field code int          # of an input that is code: what its comment says it does
                            # (a CodeEffect*; 0: not looked for, 1: nothing)
    field item ptr          # its item in the effect or the C declaration
    field item_len int
end

# What an effect or a field's type says of the code given there (`cmp:(int int -> int)`).
struct CodeEffect
    field sig Sig*          # its cells (0: the text is no effect)
    field text ptr          # as it is written, on one line
    field text_len int
    field at ptr            # where that is
    field open int          # it has `...` on both sides
    field owner Entry*      # the word that takes the code
    field name ptr          # the input's name there
    field name_len int
    field field FieldRec*   # the field that holds it (0: none), of
    field struct int        # this struct
    field next CodeEffect*  # of all there are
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
    field file File*        # the note's place (line 0: the definition's)
    field line int
    field col int
    field side int          # the side of the effect it is about (fx-side!)
end

# An operand an :asm word declares (see ad-rec).
struct OperandIn
    field name ptr
    field name_len int
    field reg int           # its register
    field gen int           # the general one -O3's text uses
    field half int          # 1, 2: the low (on top) and the high cell of a vector, which
                            # has one register, an xmm one, the low cell's here (0: a cell)
    field kind ptr          # its kind's text (0: none)
    field kind_len int
end

struct OperandOut
    field name ptr
    field name_len int
    field reg int
    field gen int
    field half int
    field cell int          # the input it is kept in the cell of (-1: stored)
    field input int         # the input whose value it is (-1: a new one)
    field kind ptr
    field kind_len int
end

# An :asm word that declares its operands (ad-tab, by entry).
struct AsmDecl
    field nins int
    field nouts int
    field ins OperandIn*    # its operands (ad-in and ad-out)
    field outs OperandOut*
    field ssa ptr           # the text -O3's SSA form reads (a string's record; 0:
                            # the word's)
    field flags int         # 1 an xmm register, 2 a register entry wr_NAME written, 16 a
                            # vector in one
    field decl ptr          # the declaration's text (a string's record)
    field wrat int          # wr_NAME's place in the output (-1: none)
    field mid ptr           # the body between the loads and the stores (-O3's, with
                            # the general registers)
    field wrl ptr           # the call of wr_NAME
    field ra int            # -O3's record of a call (ssa-decl-ra; 0: not made, -1:
                            # none)
end

# Its input k.
[*, k:int | rec:AsmDecl] -> [* | operand:OperandIn]
inline word ad-in AsmDecl.ins@ swap OperandIn.[] end

# Its output k.
[*, k:int | rec:AsmDecl] -> [* | operand:OperandOut]
inline word ad-out AsmDecl.outs@ swap OperandOut.[] end

# A local of a let block being read (locals).
struct Local
    field name ptr
    field name_len int
    field depth int         # how many blocks were open, this one with them
    field cell int          # its frame's cell
    field flags int         # 1 a value, 2 a str's two cells
    field kind ptr          # its kind's name (0: none)
    field kind_len int
    field kind_id int       # and the kind (-1: none; -2 and less: -2 - the kind its value
                            # was known to be of where a field of it was named)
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
    field template          # its tokens' template: -1 each token's own (the token it
                            # was emitted as, or the text it was copied from), -2
                            # the text at copied, else the address read for all
    field parent Region*    # the region it is a part of (a macro's output a running
                            # macro's body added to its own; 0: none)
    field copied ptr
    field lines int         # 1: its tokens have the lines they were written at
                            # (ct-parser-inject-as's)
end

# An op of a definition's code (rc-ops, see Runtime bodies as ops).
struct CodeOp
    field kind int
    field x                 # by kind
    field y
    field z
end

# The marks of the text of a linked scope, in its op's z (see l2s_landing.sl).
const LN_MARK 0xc00             # which one, in the mark
const LN_ENTER 0x400
const LN_UNLINK 0x800
const LN_START 0xc00            # (LN_DEPTH 1: it puts the frame on the chain again)
const LN_END 3
const LN_ARM 16               # a defer of a scope with a frame met: its bit set (plus the bit)
const LN_GS 1                   # the thread's block is found through GS
const LN_DEPTH 2                # times the number (255 at most)

# A definition's (rc-rec, by entry).
struct CodeOps
    field at CodeOp*
    field count int
end

# A call in a definition (cl-tab).
struct CallSite
    field by int            # the definition it is in (its entry; bit 0 set: the call
                            # is an op 7 of its ops, see rc-ops)
    field name ptr
    field name_len int
end

# An import (edges).
struct ImportEdge
    field file File*        # the file it is in
    field line int
    field col int
    field path ptr          # its target as it is written
    field path_len int
    field to File*          # the file it reads
end

# A place compile-time code tells its errors at (ct-locs).
struct CtPlace
    field file File*
    field line int
    field col int
    field tok ptr
    field tok_len int
end

# An input under the one read (see push-input).
struct InputFrame
    field cur ptr           # where its reading goes on
    field end ptr
    field line int
    field depth int         # its mdepth
    field file File*        # the file read after it (0: the same; see import-resume)
    field injected int      # tokens compile-time code injected (see exp-depth)
    field emitter WordRun*  # the immediate word whose run pushed it (0: none)
    field macro Entry*      # the macro it expands (0: none), and its name's token
    field mactok ptr
end

# An immediate word's run (emit-rec).
struct WordRun
    field entry Entry*
    field file File*        # the token's: in text an immediate word emitted, those
                            # of that one's
    field line int
    field col int
    field len int
    field by WordRun*       # the run of the word that emitted the token (0: none)
    field free
end

# An event's subscription (subs).
struct Subscription
    field id int
    field pattern StrRec*
    field handler StrRec*
    field owner Entry*      # its handler runs while this is eligible (0: none)
end

# What made a definition no file has as it is: the word compile-time code
# ran it from, the struct or the macro.
struct MadeBy
    field entry Entry*      # the definition made
    field name ptr
    field name_len int
    field file File*        # its place in a file
    field line int
    field col int
end

# A stack effect compile-time code declared (effs; see effect-of).
struct SetEffect
    field key int           # the definition's entry, or its entry + 1 for the
                            # effect on the return stack
    field ins int
    field outs int
end

# A name an aliased file defines (anames, by entry's 64 bytes).
struct AliasName
    field name ptr
    field name_len int
    field struct int        # it is a struct's
    field private int
    field prefix ptr        # what is put before it (length 0: nothing)
    field prefix_len int
    field next AliasName*   # the next with a prefix in its chain (ns-chains)
    field derived int       # a name made from the one before it (NAME!, >NAME):
                            # 1 and the bytes of it before the prefix; else 0
end

# A definition's body for compile-time code (its entry's ct).
struct CtBody
    field start ptr
    field end ptr
    field line int
    field file File*
    field code ptr          # its code (0: not compiled)
    field params ptr        # a macro's parameters
    field ends int          # what ends it: 0 `end`, 7 `;`
    field epoch int         # the rewriting rules it is read with
    field until ptr         # where its reading ended (0: not known)
    field strs int          # its inputs that are a string's two cells (see ct-str-pairs)
    field gives int         # and its results
end

# A definition's first use of a compile-only word (taints, by entry).
struct Taint
    field name ptr          # the word used
    field name_len int
    field file File*
    field line int
    field col int
    field has int           # whether it has one
    field via WordRun*      # the immediate word that emitted it (0: none)
end

# Its first recursive call of itself, an inline word's (irecs, by entry).
struct SelfCall
    field name ptr
    field name_len int
    field file File*
    field line int
    field col int
    field has int           # whether it has one
end

# A label that is another's (aliases): a clone's, a renamed word's name.
struct LabelAlias
    field name ptr          # a string's record
    field entry Entry*      # whose label it is
end

# A name a match tests that is not defined where it is (mlate, see
# match-late).
struct LateName
    field name ptr          # a copy
    field name_len int
    field file File*
    field line int          # the match's
    field col int
    field by Entry*         # the definition it is in
    field value int         # the constant's, when the program is read whole,
    field known int         # and whether it is one
end

# The start of a mapping zero-pages or grow-table made (zp-last).
struct Mapping
    field bytes int
    field prev Mapping*     # the one made before it (0: none)
end

# grow-table's: before the table, with room to 48 bytes.
struct TableMapping
    field map Mapping
    field prev TableMapping* # of the table made before it (0: none)
    field name ptr
    field name_len int
    field free
end

# The rest of the reader's state (pl-frame), shared by the positions it is
# the same at.
struct ReadState
    field end ptr           # src-end
    field depth int         # mdepth
    field floor int         # mfloor
    field file File*
    field close ptr         # in a quotation read as a token: its closing backtick
end

# A token read, by its position (tok-log), and the reader's state at the
# position, before the token.
struct ReadToken
    field at ptr
    field len_line int      # its length, its line above 32 bits
    field file              # its File, bit 48: a token the source does not have there
    field cur ptr           # (0: none the reader can be put in)
    field line int          # above its 32 bits the latest state with text injected
                            # there (see pl-push)
    field rest ReadState*
end

# A hook or an immediate word running in a text read on its own (own-enter).
struct OwnText
    field first int         # its first position
    field shift int         # how far its positions are past those of the text around
    field top int           # that one's pl-top and pl-floor
    field floor int
    field up OwnText*       # the one that the text around is read by (0: none)
end

# A state of the reader with text injected (ptop-at).
struct InjectedAt
    field pos int           # the position
    field before int        # the number of the one before it there
    field cur ptr
    field end ptr
    field line int
    field depth int
    field floor int
    field file File*
end

# The text a cimport gives (cimp-tab; the one read last: cimp-a, cimp-e,
# cimp-ls, cimp-f).
struct CimportText
    field start ptr
    field end ptr
    field line_start ptr    # of the cimport's line
    field file File*
end

# A token of an expansion told (xm-tk).
struct ToldToken
    field at ptr
    field len int
    field frames CtList*      # the expansions it is in
end

# An entry of a directory, as getdents64 gives it.
struct DirEntry
    field ino int
    field off int
    field size u16
    field type u8           # 4 a directory, 8 a file
    field name u8 1         # to its NUL
end

# A file's stat, as the kernel gives it (statbuf).
struct Stat
    field dev int
    field ino int
    field nlink int
    field mode u32
    field uid u32
    field gid u32
    field pad u32
    field rdev int
    field size int
    field blksize int
    field blocks int
    field atime int
    field atime_ns int
    field mtime int
    field mtime_ns int
    field ctime int
    field ctime_ns int
    field spare int 3
end

# -v's state (vb).
struct Verbose
    field kinds int 11      # the asm post-opt's rewrites by kind (vb-ao+ numbers them)
    field pad int
    field was int 11        # their count before a pass
    field pad2 int
    field rounds int        # the most rounds a region took
    field emit_start int    # when the emission started, and the passes (ns)
    field start int
    field emitting int
    field level int
    field issues int        # what the type check told
    field failed int        # the definition the emission stopped at (from 1; 0: none)
    field pad3 int
    field passkinds int 770 # each round's (10) passes' (7) rewrites by kind
    field ran u8 80         # whether a round's pass ran
    field ia ptr            # a diff's lists (see vb-diff)
    field ib ptr
    field pop ptr
    field cur ptr
    field prev ptr
    field pad4 int
    field da ptr            # the diff told: its two sides,
    field db ptr
    field name ptr          # the definition and the pass it is of
    field name_len int
    field pass ptr
    field pass_len int
    field defs ptr          # the definitions emitted (entries)
    field count int         # a pass's: the ops and lines before it
    field lines ptr
    field nlines int
    field ndefs int
end

# A point --coverage records (cv-tab).
struct CoverPoint
    field file StrRec*      # its path
    field line int
    field entry Entry*      # the word it is in
    field key int           # its order among the points (a match guard's: its
                            # match's); from cov-places on its byte's number (-1:
                            # its word is not reached)
end

# The place of a definition's code in the output (rc-slots): the offsets of
# its start and its end.
struct CodeSlot
    field start int
    field end int
    field entry Entry*
end

# The label of an unrolled copy (rc-lsfx, by label; its name is the copied
# label's with __unrN_M).
struct CopyLabel
    field of int            # the label it copies, + 1 (0: not a copy's)
    field loop int          # N, the loop's number
    field copy int          # and M, the copy's
end

# A line and a column (lstp: of each list literal
# open).
struct Place
    field line int
    field col int
end

# The input's state (lex-save, lex-load).
struct LexState
    field cur ptr
    field end ptr           # src-end
    field line int
    field depth int         # mdepth: of the expansions
    field tok ptr
    field tok_len int
    field tok_line int
end

# A match guard's ops (lg-mt, see lg-guard).
struct MatchGuard
    field next MatchGuard*
    field ops int           # their start and end in the log (from lg-buf)
    field ops_end int
end

# A match, as the stack effect check reads it (lg-mt).
struct MatchCells
    field cells int         # the cells it tests
    field first MatchGuard* # its guards (0: none)
    field last MatchGuard*
end

# Where a token is (wtop, pd-tok).
struct TokenPlace
    field at ptr
    field len int
    field line int
    field file File*
end

# An :asm definition's name token (asm-nt).
struct AsmName
    field name ptr
    field name_len int
    field line int
end

# A file read by a frontend.
struct FrontUnit
    field path StrRec*      # the file's
    field impl StrRec*      # the implementation's
    field entry StrRec*     # the entry's name
    field by File*          # where its frontend was selected: the file,
    field line int          # the line, the column (from 1) and the width
    field col int
    field width int
    field file File*        # the file
    field imported int      # an import in a frontend's tokens read it
    field text StrRec*
    field depth int         # its import depth (an import in a frontend's tokens:
                            # one past its unit's)
    field site ptr          # the header's text: its frontend frames' call site
end

# The text of a frontend's tokens (fe-rg).
struct FrontText
    field start ptr
    field end ptr
    field unit FrontUnit*
end

# ---- --time-report (times are ticks, the time stamp counter's)

# A phase of the compile.
struct TimeNode
    field name ptr
    field name_len int
    field parent TimeNode*
    field ticks int
    field runs int          # how often it ran
    field child TimeNode*   # its first
    field next TimeNode*    # its next sibling
    field lexing int        # the time in its own: the lexing's,
    field ct int            # compile-time code's
    field macros int        # and the macros'
    field last TimeNode*    # its last child
    field spare int
end

# A node of the call tree: a word called at compile time, or a source line
# (a child of the root).
struct CallNode
    field entry Entry*      # the word (0: a line's)
    field file File*        # the line's
    field line int
    field parent CallNode*
    field child CallNode*   # its first
    field next CallNode*    # its next sibling
    field self int          # the time in the word's own code, and in all of it
    field all int
    field calls int
    field last CallNode*    # its last child
    field longest int       # a macro's longest expansion, and its expansions'
    field tokens int        # tokens
end

# The phase the compile is in, and those around it.
struct PhaseFrame
    field node TimeNode*
    field start int
end

# A compile-time call running.
struct CallFrame
    field node CallNode*
    field start int
    field calls int         # the time of the calls in it
end

# A definition's times (by entry).
struct DefTime
    field parse int
    field emit int
end

# A word's in the whole call tree (by entry).
struct WordTime
    field calls int
    field self int
    field all int
end

# The report's state (tr).
struct TimeState
    field nodes TimeNode*   # 4096
    field nnodes int
    field at TimeNode*      # the one the compile is in
    field stack PhaseFrame* # 256 deep
    field depth int
    field busy int          # compile-time code and macros running (no lexing is
                            # counted then)
    field tsc0 int          # the counter and the clock (ns) at the start
    field clock0 int
    field on int            # 1 the report, 2 --ct-profile, 4 --macro-profile
    field cblock CallNode*  # the call tree's nodes: a block of 4096, how many of it
    field cused int         # are used, and the root
    field croot CallNode*
    field cstack CallFrame* # 4096 deep
    field cdepth int
    field defs DefTime*
    field defs_room int
    field last_line CallNode*
    field shown int         # the definitions shown
    field json int          # its format (0: text)
    field path ptr          # its file (0: stderr)
    field stacks_path ptr   # the collapsed stacks'
    field early int         # the time before the report began (ns)
    field emit_t int        # the code emission's time in a word's emission,
    field emit_depth int
    field asm_t int         # and the assembly pass's
    field rate int          # ticks in a microsecond
    field total int
    field spare int 5
end

# ---- Compile-time values

# A value: its kind (0 an integer, 1 a string, 2 a list, 3 a token, 4 Syntax,
# 5 a source cursor, 7 nil, 8 a map, 9 a RewriteHandle, 10 a TokenHookHandle,
# 11 a DefinitionHandle) and its cell.
struct Value
    field kind int
    field payload
end

# A string's record, its bytes and a 0 after it.
struct StrRec
    field len int
end

struct CtList
    field count int
    field room int
    field items Value*
end

struct CtMap
    field keys CtList*
    field vals CtList*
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

# ---- Blocks, rewrites, packs

# An open block of code being read (ctl), and what it is (ctl-fr, by the
# same index).
struct Block
    field kind int
end

# What a word does with blocks, as every scan ahead asks it: the definitions say it (the
# language's in stdlib/core/blocks.sl, the program's own), not the compiler.
const ROLE_NONE 0
const ROLE_OPENS 1          # opens a block (or is for later)
const ROLE_CLOSES 2         # closes one: `end`, `again`
const ROLE_CHAIN 3          # goes on with one after a condition that ends with a word: `elif`
const ROLE_CHAINIF 4        # that word, which opens a block elsewhere: `if`
const ROLE_GOES_ON 5        # goes on with one: `else`, `do`

# An operation of a block word, and a block word (see l2s_blockwords.sl).
struct BlockOp
    field op int
    field a int             # its labels, by their places in the word's
    field b int
end
struct BlockWord
    field name StrRec*
    field type StrRec*      # of the block it opens
    field after StrRec*     # the type of the block it goes on with (0: none)
    field then StrRec*      # the word that goes on with its block (0: `end` closes it)
    field opens int
    field loop int
    field isfor int         # it has a for_begin
    field isif int
    field iselse int
    field binds int         # `names`: the names after it, to `in`, are locals for its block
    field scoped int        # `scope`: its block is one a defer belongs to
    field scope_in int      # so is its block, or that of the word that goes on with it
    field leave StrRec*     # the word called at every way out of its block (0: none)
    field later int         # its text is run where the scope it is in is left
    field clauses int       # `clauses`: its block is a match's
    field kind int          # as Block.kind
    field cont int          # a loop's labels for continue and break (-1: none)
    field brk int
    field nlabs int
    field names int 8       # its labels: what bw-names has of each
    field order int 8       # and the order they are numbered in
    field places int        # which of them it places (bits),
    field placed int        # and which where the word is
    field nstart int
    field nend int
    field ops BlockOp 12
end
# A block one opened: its labels, by their places in the word's.
struct WordFrame
    field def BlockWord*    # 0: it is another's block
    field labs int 8
    field shown int 8
    field used int          # 1 a continue goes to its label, 2 a break
    field placed int        # the labels placed (bits)
    field first int         # `names`: nlocals (compile-time code's: CtFrame.nloc) and let-nst before
    field nst int
    field depth int         # mdepth where it opened
end

struct BlockFrame
    field frame CtMap*        # compile-time code's frame (0: the compiler's own block)
    field type int          # see ctl-type-name
    field given int         # the line of a block word's
    field line int          # where it opens
    field withs int         # the let frames open before it (wdepth)
    field col int
    field w WordFrame       # a block word's block
end

# Where a token compile-time code emitted is from (so-ob, eo-tab, ao-tab).
struct Origin
    field at                # its address (ao), or its offset in the text (so, eo)
    field kind int          # 0 a token value, 1 text copied from a source
    field from ptr          # the TokenValue, or the text's address
    field len int
end

# A language pack (lp-tab).
struct Pack
    field name StrRec*
    field active int
    field meta CtMap*
    field owned CtList*       # the names of its words and macros,
    field macros CtList*      # and whether each is a macro
    field removed int
end

# A token hook (hk-tab).
struct Hook
    field id int
    field pack Pack*        # (0: none)
    field handler StrRec*
    field priority int
    field enabled int
    field removed int
    field words CtList*       # the tokens it runs on (strings; 0: on all)
    field mask int          # a bit for each of them (hook-bit)
end

# An element of a rewrite rule's pattern.
struct RuleElem
    field kind int          # 0 a literal, 1 *, 2 a capture
    field text StrRec*      # its text, or the capture's name
    field constraint int    # as match's
    field negated int
    field min int
    field max int           # (-1: no bound)
    field seq int           # it captures a sequence
end

# A part of its replacement.
struct RulePart
    field kind int          # 0 a literal, 1 a capture's token, 2 a capture's tokens
    field text StrRec*
end

# A rewrite rule (rw-rules).
struct Rule
    field id int
    field stage int         # 0 reader, 1 grammar
    field order int
    field name StrRec*
    field pattern CtList*     # as given (strings)
    field replacement CtList*
    field elems RuleElem*
    field nelems int
    field least ptr         # by element: the fewest tokens those from it on take
    field parts RulePart*
    field nparts int
    field priority int
    field enabled int
    field pipeline StrRec*
    field guard StrRec*     # (0: none)
    field pack Pack*        # the pack that owns it (0: none)
    field applied int       # how often
    field free int
end

# An operation of a compiled body (see cg-op).
struct CgOp
    field op int
    field arg
end

# A compiled body.
struct CgCode
    field cells int         # its frame's
    field count int
    field ops CgOp 1        # count of them
end

# A word compile-time code runs, its ct.execute.end to come (cx-tab).
struct CtRun
    field name ptr
    field name_len int
    field start int         # when it began (now-ns)
end

# ---- An ELF file: its header, a program header, a section header, a symbol,
# an entry of .dynamic
struct ElfHdr
    field ident u8 16
    field type u16
    field machine u16
    field version u32
    field entry int
    field phoff int
    field shoff int
    field flags u32
    field ehsize u16
    field phentsize u16
    field phnum u16
    field shentsize u16
    field shnum u16
    field shstrndx u16
end

struct ElfPhdr
    field type u32
    field flags u32
    field offset int
    field vaddr int
    field paddr int
    field filesz int
    field memsz int
    field align int
end

struct ElfShdr
    field name u32          # in the sections' names
    field type u32
    field flags int
    field addr int
    field offset int
    field size int
    field link u32
    field info u32
    field addralign int
    field entsize int
end

struct ElfSym
    field name u32          # in the symbols' names
    field info u8           # the type, the binding * 16
    field other u8          # the visibility
    field shndx u16
    field value int
    field size int
end

struct ElfDyn
    field tag int
    field val int
end

# A relocation with its addend, in an ELF file.
struct ElfRela
    field offset int
    field info int          # the type, the symbol << 32
    field addend int
end

# A source added.
struct AddedSource
    field text StrRec*
    field handler StrRec*   # what added it
    field file File*        # the place of the call
    field line int
    field read File*        # the file it is read as (0 until then)
end
