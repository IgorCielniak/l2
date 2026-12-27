# l2s's SSA form (-O3): the pass over each definition's ops into a graph
# of values in SSA form, its passes over that graph, the allocation of
# registers and the code written from it, with the words called with
# their arguments in registers (wr_NAME), is l2s_ssa_c.sl, whose code has
# the shape of C.  This file is the C world that code sees: its memory
# model, the C library it calls, and the structures it reads (Word,
# Definition, Op, EmitContext ...: "the form's" below) made from l2s's
# dictionary and ops.
#
# The memory model of l2s_ssa_c.sl: scalar locals are
# let names, a cell each; a word's struct and array locals are its frame
# (struct NAMEFrame, fr in the word) on a stack of their own (cstk), which
# each way out of the word gives back; globals are in a block of memory
# (cglob).  A 32-bit int is kept sign-extended in its cell (sx32 where C
# narrows).  The structs made by the million (IrValue, IrBlock, IrEdge ...)
# hold their ints in 4 bytes and their flags in 1.

inline :asm cstk [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3400] } ;       # the struct and array locals' stack (its top)
inline :asm cglob [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3408] } ;      # the translated code's globals
inline :asm tx-stk [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3410] } ;     # the texts being formatted (24 bytes each:
inline :asm tx-n [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3418] } ;       # address, length, room), how many
inline :asm ssa-ctx [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3420] } ;    # the form's EmitContext, the Dictionary, the
inline :asm ssa-dict [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3428] } ;   # Parser (the definitions), the builder
inline :asm ssa-parser [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3430] } ;
inline :asm ssa-builder [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3438] } ;
inline :asm ssa-bad [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3440] } ;    # a word the form cannot take was met: the
                                        # definition's code is l2s's own
inline :asm ssa-strs [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3448] } ;   # each string literal's label (C string), by
                                        # its number; the room
inline :asm ssa-scap [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3458] } ;
inline :asm opt-o3 [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3460] } ;     # -O3: the SSA form
inline :asm ssa-ready [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3468] } ;  # its structures made
inline :asm ssa-alias [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3470] } ;  # the definition's merged labels: pairs of label and the one it is
inline :asm ssa-nalias [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3488] } ; # their count
inline :asm ssa-ext [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3490] } ;    # the C calls l2s wrote as text: where in the code, the
inline :asm ssa-next [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3498] } ;   # function, the count a variadic one took, its text and
inline :asm ssa-extcap [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x34a0] } ; # whether its result is pushed (48 bytes each), how many, the room
inline :asm ca-bins [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x34a8] } ;    # the C world's heap: its free blocks by size class,
inline :asm ca-cur [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4590] } ;     # where the next block is carved from the chunk, the
inline :asm ca-end [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x4598] } ;     # chunk's end
inline :asm opt-irrep [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3478] } ;  # --ir-report: each definition's fate on stderr
inline :asm opt-irdump [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x3480] } ; # --dump-ir: the form of each on stderr

# ---- The structures it reads ------------------------------------------------------------

struct IntVec               # numbers, a cell each
    field data ptr
    field len int
    field cap int           # how many there is room for
end

struct StrVec               # C strings
    field data ptr
    field len int
    field cap int
end

struct CBuf                 # a text being made
    field data ptr
    field len int
    field cap int
end

struct StrMap               # by C strings (hashed, open addressing)
    field keys ptr          # C strings (0: a free place)
    field values ptr
    field cap int
    field len int
end

struct Op
    field kind int          # 0 a literal, 1 a word, 2 a jump when 0, 3 a jump, 4 a label,
                            # 5 a `for`'s start, 6 its end, 7 its count dropped, 8 a list of
                            # numbers, 11 a return, 14 a word's address, 15 and 16 a match's
                            # choice and its end, 17 another
    field lit_kind int      # a literal's: 0 an integer, 1 a float, 2 a string; a label's: 1 one
                            # jumped back to (ir_body_facts); a word's: 1 a + whose operands
                            # are taken in turn (ssa-turned-sum?)
    field loc 8             # its place: a token of l2s's
    field data 8            # its value, name or label
    field data_end 8        # a loop's second label; a word's Word once looked up (ir_op_word)
end

struct OpVec
    field data Op*
    field len int
    field cap int
end

struct SsaAlias          # a label merged into another
    field from int
    field to int
end

struct ExtCall              # a C call l2s wrote as text
    field start int         # where in the code, how long
    field len int
    field entry Entry*
    field nargs int         # a variadic call's count (-1: none)
    field text ptr
    field pushed flag       # its result is pushed by the op after the text
end

struct CovText              # the points of an op (--coverage)
    field text ptr          # 0: none
    field after flag        # it goes after the op
end

struct KeySlot              # a line's text, hashed, and how often it was met
    field hash int
    field seen int
end

struct FileKeys             # the keys of a file's lines (g_ir_pk)
    field next FileKeys*
    field file File*
    field keys ptr
end

struct ProfHead             # l2prof.out's start (its LineRows after it)
    field magic int
    field base int          # where the profiler's code was
    field depth int         # the calls a sample has at most
    field rows int
end

struct LineRow              # a row of __l2_prof_lines
    field at ptr            # where the line's code starts
    field key int
end

struct LineCount            # --profile-use's count of a line
    field key int
    field own int           # the samples in its code
    field within int        # and those in words called from it
    field last int          # the last sample counted there, or a definition's mark
end

struct MatchTest            # a { } list's or a string's
    field kind int
    field a int
    field b int
    field str ptr
    field len int
end

struct MatchClause          # as a spec has it
    field tests MatchTest*
    field n int
    field label ptr         # the clause body
    field cov ptr           # the word that counts its tests (--coverage), or 0
    field guard OpVec*
end

struct MatchSpec
    field clauses MatchClause*
    field len int
    field cap int
    field default_label ptr
    field end_label ptr     # after the last clause
    field is_str int
end

struct MatchTests           # a clause's, as the form's plan has them
    field tests MatchTest*
    field n int
    field guard OpVec*
    field label ptr
    field cov ptr
end

struct MatchPlan
    field is_str int
    field clauses MatchTests*
    field n int
end

struct BssList              # a { } list
    field size int
    field n int             # the values written, the rest 0
    field values ptr
    field ct_storage ptr
    field label ptr         # its storage's
end

struct StackEffect
    field comment int       # there is an effect comment
    field exact int
    field has_in int
    field has_out int
    field in int            # the cells it takes
    field out int           # and leaves
    field in_tag ptr
    field out_tag ptr
end

struct Definition
    field name ptr
    field body OpVec
    field immediate int
    field compile_only int
    field runtime_only int
    field terminator ptr
    field inline_def int
    field preserve_def int
    field ct_depth int
    field fx StackEffect
    field gotos StrVec      # the labels its `goto`s name
    field l2s_entry Entry*  # its dictionary entry
    field l2s_refused int   # not all its ops are the form's
    field l2s_share int     # its samples plus 1 (see pgo-def-share)
    field body_facts int    # what inlining asks of its body (see ir_body_facts), + 4; 0: not read
end

struct AsmDefinition
    field name ptr
    field body ptr
    field immediate int
    field compile_only int
    field runtime_only int
    field effect_string_io int
    field inline_def int
    field preserve_def int
    field fx StackEffect
    field info_body ptr     # the body the five below were read from (0: none yet)
    field info_inline_ok int
    field info_sc_op int
    field info_ir_known int
    field info_ir_label ptr
    field info_fold int     # the constant folder's body for it, + 1 (0: none)
    field clobber_body ptr  # the body the masks below were read from
    field clobber_mask int
    field called_mask int
    field rasm_body ptr     # the body read as code on registers, the effect it was read
    field rasm_in int       # for, and what was read (0: it is not that)
    field rasm_out int
    field rasm ptr
    field l2s_entry Entry*  # its dictionary entry
    field twice_body ptr    # the body `twice` was read from
    field twice int
end

struct Word
    field name ptr
    field immediate int
    field compile_only int
    field runtime_only int
    field is_extern int
    field extern_inputs int
    field extern_outputs int
    field in_place int
    field extern_arg_types ptr
    field extern_arg_count int
    field extern_variadic int
    field extern_ret_type ptr
    field inline_def int
    field noinline int
    field definition Definition*
    field asm_def AsmDefinition*
    field macro_body ptr
    field macro_expansion ptr
    field ct_intrinsic ptr
    field intrinsic ptr
    field with_op int       # 1 opens the frame of a `with`, 2 closes it, 3 a local's cell
    field with_a int
    field with_b int
    field l2s_entry Entry*  # its dictionary entry
    field l2s_refused int   # a word the form does not take
    field returns_twice int
    field noreturn int
end

struct Form                 # a definition of the program
    field kind int          # 0 a Definition, 1 an AsmDefinition
    field ptr ptr
end

struct FormVec
    field data Form*
    field len int
    field cap int
end

struct Parser
    field dictionary ptr
    field module FormVec
end

struct FunctionEmitter
    field text StrVec*      # the lines written
    field debug_enabled int
end

struct EmitContext
    field emission ptr
    field dictionary ptr
    field string_labels StrMap
    field externs StrMap
    field label_cache StrMap
    field unique_id int
    field debug int
    field pending_va int    # the extra arguments of the variadic extern called next (-1: none)
    field reach StrMap*
    field rstack_fail_used int
    field string_counter int
    field float_labels StrMap
    field float_counter int
    field bss_list_counter int
    field generated_bss StrVec
end

struct Fx                   # an op's effect on the data stack
    field kind int          # 0 not known, 1 an effect, 2 it does not return
    field net int
    field needs int         # the cells it reads (-1: not known)
end

struct IrRegWord            # a word called with its arguments in registers
    field in int            # how many (-1: it is not one)
    field out int
    field xmm int           # which of them are in xmm registers (a mask)
end

struct IrAsmRegs            # an :asm body read as code on registers (see ir_asm_regs)
    field nargs i32
    field arg_cell i32 6    # the argument cells it loads (0: the top)
    field arg_reg i32 6     # the registers (ir_regs) they go into
    field out_from i32 16   # each result cell (0: the top): the argument cell it is, -1: the
                            # result register, -2: the second one
    field out_reg i32       # the register its result is in (-1: none)
    field code ptr          # the instructions between, a line each
    field clobbers i32      # the registers it changes: the code's, the arguments' and the result's
    field fp i32            # what it does with doubles (see ir_fp_op; 0: nothing)
    field sized i32         # what it does as one load, store or sign extension, or that it copies
                            # or compares bytes (ir_sized_op; 0: not read)
    field vec i32           # with vectors (l2s_ssa_vec.sl): 1 an operation, 2 a load, 3 a store,
                            # 4, 5 those of a multiple of 16 (the registers: 0-15 general,
                            # 16-31 xmm)
    field vmask i32         # ... the arguments that are vectors (bit 15: the result)
    field mods i32          # ... the xmm registers the code writes
    field lines i32         # ... and its lines
    field out2 i32          # 1 + the general register of a second result (0: none)
end

struct IrValue
    field kind i32          # see ir_kind_names
    field block i32
    field a i32             # operands (value numbers), -1 for none
    field b i32
    field k int             # const: the value; entry: the cell; param: its index; cmp: the
                            # condition (see ir_cc); loadb, storeb: twice the size's logarithm
                            # (bytes; a cell's load and store have kinds of their own), + 1
                            # for a load that extends the sign
    field label ptr         # addr: the label
    field c i32             # load, store: the address is a (or none: -1) + c * scale + disp
    field scale i32         # rcall, rres: twice the mask of xmm arguments and results, + 1
    field disp int
    field asm_def AsmDefinition*    # call: the :asm word put in place (else `label` is called)
    field args i32 6        # syscall: its arguments (first to rdi), k its number
    field nargs i32
    field vec i32           # 1 a vector; a load, a store: 2 a cell of one at a multiple of 16
    field ext Word*         # call: the C function called (an extern), else 0
    field reads i32         # call: :asm code keeping to its cells: the cells it reads + 1 (0:
                            # any), and r12's move after it; a variadic C function's call
    field moves i32         # (reads 0): moves is its extra arguments + 1
    field rasm IrAsmRegs*   # syscall: an :asm word's code on registers in its place (k unused)
    field jump u8           # call: `jmp` to the address a (the word ends there)
    field twice u8          # call: of a word that returns twice
    field qcall u8          # call: through a word's address (the stdlib's qcall)
    field pure u8           # rcall: of a pure word (merged and hoisted)
    field loc i32           # its place in g_ir_vloc
end

struct ValueVec
    field data IrValue*
    field len int
    field cap int
end

struct IrEdge
    field target i32
    field pad0 i32
    field args IntVec       # what it passes for the target's parameters
end

struct IrState              # the stacks and locals at a point
    field base i32          # the data stack: so many entry cells consumed,
    field pad0 i32
    field vals IntVec       # and these above them (bottom first; a local's address is -2 - k)
    field rvals IntVec      # the return stack: what the word pushed (bottom first)
    field nlocals i32       # the locals of the `with` frame (-1: none)
    field pad1 i32
    field locals IntVec
    field frames IntVec     # the open `with` frames' sizes, outermost first (locals holds them all)
    field frame_rs IntVec   # ... and the return stack's cells (rvals) when each opened: its end
                            # drops those above
    field off i32           # cells r12 moved since the word started (calls move it)
    field mem u8            # the cells below may differ from the word's start: read them from memory
    field pad2 3
    field dyn i32           # where `off` counts from: 0 the word's start, else the call of a word
                            # whose effect is not known it came after (r12 anywhere then: where
                            # code joins, a way from another start takes the block's as its own,
                            # all its cells where r12 says, as code at -O2 has them)
    field roff i32          # cells of the caller's return stack taken (r13 moved up by as many)
end

struct IrBlock
    field label ptr         # the op label it starts at, or 0
    field params IntVec
    field insns IntVec
    field term i32          # 0 none, 1 a jump, 2 a branch, 3 a return
    field cond i32          # branch: the value tested (nonzero: then)
    field then_e IrEdge     # (a jump's too)
    field else_e IrEdge
    field ret_base i32      # ret: the data stack left
    field way_mem i32       # its state's `mem` where it goes on (ir_widen)
    field ret_vals IntVec
    field ret_mem u8        # ret: after a call (the cells are no longer the word's start's)
    field loop u8           # jumped back to: all its values are parameters, and those it makes
                            # leave it in parameters (`closed`: the blocks it goes to)
    field closed u8
    field deferred u8       # its parameters are not made yet (ir_start_params)
    field ret_adj i32       # ret of a register body: cells r12 goes back up
    field ret_off i32       # ret: r12's offset in cells there (calls moved it)
    field has_state u8
    field started u8
    field flat u8           # the data stack all in memory at entry (ways in write theirs back)
    field pad2 1
    field state IrState     # at entry: vals, rvals and locals are its params
    field preds IntVec      # incoming edges: block * 2 + (0 then, 1 else)
end

struct IrBuilder
    field ctx EmitContext*
    field values ValueVec
    field blocks IrBlock*
    field nblocks int
    field capblocks int
    field order IntVec      # blocks in the order emitted
    field labels StrMap     # op label -> block + 1
    field minbase StrMap    # label -> entry cells its block takes (after a restart)
    field memmode StrMap    # label -> its block reads the cells below from memory (after a restart)
    field flat StrMap       # label -> its block has the data stack all in memory (after a restart)
    field dynjoin StrMap    # label -> the ways into its block leave the stack at depths that
                            # differ: all in memory, r12 where each way leaves it (a start for `off`)
    field loops StrMap      # label -> it is jumped back to (after a restart)
    field changes int       # counts the changes of the passes ir_due? knows
    field ran_at int        # `changes` as the pass now running began
    field clean int 7       # `changes` + 1 as each last ran and changed nothing
    field cur int           # the block being built, -1: unreachable code
    field st IrState
    field entry IntVec      # entry cell -> its value, -1
    field fail ptr          # why the form does not take it
    field restart int
    field expansions int
    field inlined_ops int   # the ops of the bodies inlined so far
    field inl_names StrVec  # the word each inlined copy (__irN) is of
    field inl_restarts StrMap       # the restarts each word's copies caused
    field callnot StrMap    # the words called, not inlined, after their copies' second (the word
    field reflatten int     # flattened again)
    field dom_cache IrDomCache*     # the dominators last made, and the edges they were made of
    field stack_calls int   # a register body that calls words on the stack: from its start r12
                            # is below its arguments' cells, which hold them, as a word's on the
                            # stack do (kept over restarts)
    field dyn_count int     # calls of words whose effect is not known (each a start for `off`):
    field dynamic int       # how many so far; whether there is one (the word's effect is then
                            # not known either)
    field values_hint int   # the values its array starts with room for (from the word's size)
    field nmade int         # the values made, before ir_compact dropped those not read
    field mem_locals int    # some `with` locals' addresses are taken as values: these locals are
    field mem_all int       # in the frame, read and written through their addresses; after a few
    field nescaped int      # such, every local (mem_all); which ones: bits of mem_local (below
    field mem_local int 4   # 256). Kept over restarts
    field nframe_locals int
    field lists IntVec      # list literals open: the stack's depth at `[` and its block, in pairs
end

# ---- The C model's own operations ------------------------------------------

# (shifts, not :asm reading the cell: -O3 keeps them in registers)
inline word sx8 56 shl 56 sar end
inline word sx32 32 shl 32 sar end
inline word zx32 32 shl 32 shr end
# (a 32-bit int field of a struct laid out as C does: -O3 makes each a
# movsxd, mov or 32-bit store in place)
#ci32@ [* | addr:ptr] -> [* | n:int]
:asm ci32@ [* | addr:ptr:rax] -> [* | n:int:rax] { movsxd rax, dword [rax] }
;
#cu32@ [* | addr:ptr] -> [* | n:int]
:asm cu32@ [* | addr:ptr:rax] -> [* | n:int:rax] { mov eax, dword [rax] }
;
#ci32! [*, addr:ptr | n:int] -> [*]
:asm ci32! {
    mov rax, [r12]
    mov rcx, [r12 + 8]
    mov dword [rcx], eax
    add r12, 16
}
;
#ctz64 [* | x] -> [* | n:int]
# Its trailing zero bits (x not 0).
inline :asm ctz64 {
    bsf rax, [r12]
    mov [r12], rax
} ;

#c-tri_u128 [* | n:int] -> [* | t]
# (n n + 1) / 2 of n as 64 bits (C's through 128 bits).
word c-tri_u128
    dup 1 band if dup 1 + 1 shr * else dup 1 shr swap 1 + * end
end

# ---- The C library ---------------------------------------------------------

# The C world's heap: a block of up to 1008 bytes is taken from a free list
# of its size class (16-byte steps, its head included), a larger one, up
# to 1 GiB, is a power of two of bytes (class 100 + its log) from its
# class's list; a block freed goes on its class's list.  A block no list
# has is carved from a chunk of 4 MiB mapped for the heap (one over 1 MiB
# mapped on its own), memory not used before: all 0, which c-zalloc does
# not clear again.  (Not the stdlib's halloc: it looks its free list
# through for each block.)  A larger block still is halloc's.  The cell
# before a block holds its class (0: halloc's, its size in the cell
# before).

#ca-log2up [* | n:int] -> [* | k:int]
# The least k with 2^k >= n (n > 1).
inline :asm ca-log2up [* | n:int:rax] -> [* | k:int:rax] {
    dec rax
    bsr rax, rax
    inc rax
} ;

global ca-warm      # the chunk's pages before it are there

#ca-warm-to [* | end:ptr] -> [*]
# The chunk's pages up to it, and those after it to 128 KiB, given at once
# (half the cost of a fault for each); a large block's as they are used.
word ca-warm-to
    let e in
        e ca-warm @ - 65536 > if e 4095 + -4096 band ca-warm! ret end
        ca-warm @ 131072 ca-end @ ca-warm @ - min 23 syscall.madvise drop
        ca-warm @ 131072 + ca-warm!
    end
end

#ca-carve [* | n:int] -> [* | p:ptr]
# n bytes (a multiple of 16) of the current chunk, a new chunk of 4 MiB
# mapped when it has not the room.
word ca-carve
    ca-cur @ over + ca-end @ > if
        # (4 MiB with zero-pages' own cells)
        4194288 zero-pages
        dup 4194288 + ca-end swap !
        dup 16 - ca-warm!
        ca-cur swap !
    end
    ca-cur @ dup rot + dup ca-cur swap !
    dup ca-warm @ > if ca-warm-to else drop end
end

#ca-get [* | n:int] -> [*, p:ptr | fresh:flag]
# n bytes, 16-byte aligned, and whether they are memory not used before
# (all 0).
word ca-get
    ca-bins @ 0 == if 136 8 * halloc dup 136 8 * 0 fill-bytes ca-bins swap ! end
    dup 1008 > over 1073741824 <= and if
        ca-log2up 100 +
        let c in
            ca-bins @ c 8 * + @
            dup if
                dup @ ca-bins @ c 8 * + swap !
                0 ret
            end
            drop
            1 c 100 - shl 16 +
            dup 1048592 > if
                zero-pages
            else
                ca-carve
            end
            dup 8 + c !
            16 + 1
        end
        ret
    end
    dup 1008 <= if
        15 + 4 shr 1 +
        let c in
            ca-bins @ c 8 * + @
            dup if
                dup @ ca-bins @ c 8 * + swap !
                0 ret
            end
            drop
            c 16 * ca-carve
            dup 8 + c !
            16 + 1
        end
        ret
    end
    dup 16 + halloc
    dup rot !
    dup 8 + 0 !
    16 + 0
end

#ca-alloc [* | n:int] -> [* | p:ptr]
# n bytes, 16-byte aligned.
word ca-alloc ca-get drop end

#ca-free [* | p:ptr] -> [*]
word ca-free
    dup 8 - @
    dup 0 == if drop 16 - hfree ret end
    let p c in
        p ca-bins @ c 8 * + @ !
        ca-bins @ c 8 * + p !
    end
end

#ca-realloc [*, p:ptr | n:int] -> [* | p':ptr]
# p's block made n bytes (p itself when it has the room).
word ca-realloc
    over 0 == if nip ca-alloc ret end
    over 8 - @ dup 0 == if drop over 16 - @ elif dup 100 >= if 100 - 1 swap shl else 16 * 16 - end
    let p n cap in
        n cap <= if p ret end
        n ca-alloc
        dup p cap memmove
        p ca-free
    end
end

#c-xmalloc [* | size:int] -> [* | p:ptr]
word c-xmalloc dup 0 == if drop 8 end ca-alloc end
#c-xrealloc [*, p:ptr | size:int] -> [* | p:ptr]
word c-xrealloc
    over 0 == if nip c-xmalloc ret end
    dup 0 == if drop 8 end ca-realloc
end
word c-realloc c-xrealloc end
#c-free [* | p:ptr] -> [*]
word c-free dup 0 == if drop ret end ca-free end
#c-exit [* | code:int] -> [*]
word c-exit exit end

#c-memset [*, p:ptr, c:int | n:int] -> [* | p:ptr]
# (C's memset).
word c-memset
    let p c n in
        p n c fill-bytes
        p
    end
end
#c-memcpy [*, d:ptr, s:ptr | n:int] -> [* | d:ptr]
word c-memcpy
    let d s n in
        d s n memmove
        d
    end
end
word c-memmove c-memcpy end

#c-memchr [*, p:ptr, c:int | n:int] -> [* | q:ptr]
# (0: none).
word c-memchr
    let p c n in
        0
        while dup n < do
            p over + u8@ c 255 band == if p + ret end
            1 +
        end
        drop 0
    end
end

#c-strlen [* | s:ptr] -> [* | n:int]
word c-strlen
    dup
    while dup u8@ 0 != do 1 + end
    swap -
end

#c-strcmp [*, a:ptr | b:ptr] -> [* | r:int]
word c-strcmp
    let a b in
        begin
            a u8@ b u8@
            over over != if - ret end
            drop 0 == if 0 ret end
            a 1 + a! b 1 + b!
        again
    end
end

#c-strncmp [*, a:ptr, b:ptr | n:int] -> [* | r:int]
word c-strncmp
    let a b n in
        0
        while dup n < do
            a over + u8@ b 2 pick + u8@
            over over != if - nip ret end
            drop 0 == if drop 0 ret end
            1 +
        end
        drop 0
    end
end

#c-tolower [* | c:int] -> [* | c:int]
word c-tolower dup 'A' >= over 'Z' <= and if 32 + end end

#c-strncasecmp [*, a:ptr, b:ptr | n:int] -> [* | r:int]
word c-strncasecmp
    let a b n in
        0
        while dup n < do
            a over + u8@ c-tolower b 2 pick + u8@ c-tolower
            over over != if - nip ret end
            drop 0 == if drop 0 ret end
            1 +
        end
        drop 0
    end
end
#c-strncasecmp_all [*, a:ptr | b:ptr] -> [* | r:int]
word c-strncasecmp_all 0x7fffffffffffffff c-strncasecmp end

#c-strrchr [*, s:ptr | c:int] -> [* | p:ptr]
# (0: none).
word c-strrchr
    let s c in
        0 s
        begin
            dup u8@ c 255 band == if nip dup end
            dup u8@ 0 == if drop ret end
            1 +
        again
    end
end

#c-isxdigit [* | c:int] -> [* | flag:flag]
word c-isxdigit
    dup c-isdigit swap 32 bor dup 'a' >= swap 'f' <= and or
end

#c-asm_value [*, equs, term | out:ptr] -> [* | ok:flag]
# A constant term: l2s's oa-value (its equs l2s's).
word c-asm_value
    let e t out in
        t dup c-strlen oa-value
        dup if drop out swap ! 1 else nip end
    end
end

#c-asm_qualify [*, name:ptr | scope] -> [* | s:ptr]
# A label as written (l2s qualifies it when it makes the fixup).
word c-asm_qualify drop c-str-of-cstr end

#c-asm_resolve [*, enc:ptr, name:ptr | out] -> [* | 0]
# (the labels are placed after the code is read)
word c-asm_resolve 2drop drop 0 end

#c-strchr [*, s:ptr | c:int] -> [* | p:ptr]
# (0: none; the NUL found for c 0).
word c-strchr
    let s c in
        s
        begin
            dup u8@ c 255 band == if ret end
            dup u8@ 0 == if drop 0 ret end
            1 +
        again
    end
end

#c-strstr [*, s:ptr | t] -> [* | p:ptr]
# (0: none).
word c-strstr
    let s t in
        t c-strlen
        let n in
            s
            begin
                dup t n c-strncmp 0 == if ret end
                dup u8@ 0 == if drop 0 ret end
                1 +
            again
        end
    end
end

#c-strcspn [*, s:ptr | reject:ptr] -> [* | n:int]
word c-strcspn
    let s r in
        0
        while s over + u8@ dup 0 != if r swap c-strchr 0 == else drop 0 end do 1 + end
    end
end

word c-isspace dup 32 == swap dup 9 >= swap 13 <= and or end
word c-isdigit dup '0' >= swap '9' <= and end
word c-isalpha 32 bor dup 'a' >= swap 'z' <= and end
word c-isalnum dup c-isdigit swap c-isalpha or end

#c-digit [*, c:int | base:int] -> [* | digit:int]
# (-1: not one).
word c-digit
    let c b in
        c c-isdigit if c '0' - else
            c c-isalpha if c 32 bor 'a' - 10 + else -1 end
        end
        dup b >= if drop -1 end
    end
end

#c-strtol [*, s:ptr, endp:ptr | base:int] -> [* | n:int]
# (C's strtol, without its overflow).
word c-strtol
    let s e b in
        s
        while dup u8@ c-isspace do 1 + end
        0
        let p neg in
            p u8@ '-' == if 1 neg! p 1 + p! elif p u8@ '+' == if p 1 + p! end
            b 0 == b 16 == or if
                p u8@ '0' == p 1 + u8@ 32 bor 'x' == and p 2 + u8@ 16 c-digit 0 >= and if
                    p 2 + p! 16 b!
                end
            end
            b 0 == if p u8@ '0' == if 8 else 10 end b! end
            0 p
            let v q in
                while q u8@ b c-digit dup 0 >= if v b * + v! 1 else drop 0 end do
                    q 1 + q!
                end
                e if e q p == if s else q end ! end
                v neg if 0 swap - end
            end
        end
    end
end
#c-atoi [* | s:ptr] -> [* | n:int]
word c-atoi 0 10 c-strtol end

#c-getenv [* | name:ptr] -> [* | value:ptr]
# (0: none).
word c-getenv dup c-strlen oa-getenv end

#c-qsort [*, base:ptr, n:int, size:int | cmp:ptr] -> [*]
# C's qsort (stable: a merge sort).
word c-qsort
    let base n size cmp in
        n 2 < if ret end
        n size * ca-alloc
        let tmp in
            1
            let w in
                while w n < do
                    0
                    let lo in
                        while lo n < do
                            lo w + n min lo w 2 * + n min
                            let mid hi in
                                lo mid 0 0
                                let i j k x in
                                    lo i! mid j! lo k!
                                    while k hi < do
                                        i mid < if
                                            j hi < if
                                                base i size * + base j size * + cmp call sx32 0 <=
                                            else 1 end
                                        else 0 end
                                        if
                                            tmp k size * + base i size * + size memmove
                                            i 1 + i!
                                        else
                                            tmp k size * + base j size * + size memmove
                                            j 1 + j!
                                        end
                                        k 1 + k!
                                    end
                                end
                            end
                            lo w 2 * + lo!
                        end
                    end
                    base tmp n size * memmove
                    w 2 * w!
                end
            end
            tmp ca-free
        end
    end
end

# ---- vectors (CBuf: data, len, cap) ----------------------------------------

#vec-room [*, v:CBuf | size:int] -> [*]
# Room for one more element of size bytes.
word vec-room
    over dup CBuf.len@ swap CBuf.cap@ < if 2drop ret end     # (the room there: no frame)
    let v:CBuf s in
        v.cap@ 2 * 8 max
        let c in
            v.data@ if v.data@ c s * ca-realloc else c s * ca-alloc end
            dup 0 == if "out of memory" l2s-die end
            v.data!
            c v.cap!
        end
    end
end
#vec-push [*, v | x] -> [*]
word vec-push
    over 8 vec-room
    over dup CBuf.data@ swap CBuf.len@ 8 * + swap !
    dup CBuf.len@ 1 + CBuf.len!
end
#vec-push-agg [*, v, src:ptr | size:int] -> [*]
word vec-push-agg
    let v:CBuf s n in
        v n vec-room
        v.data@ v.len@ n * + s n memmove
        v.len@ 1 + v.len!
    end
end
#vec-init [* | v] -> [*]
word vec-init dup 0 CBuf.data! dup 0 CBuf.len! 0 CBuf.cap! end
#vec-free [* | v] -> [*]
word vec-free dup CBuf.data@ c-free vec-init end

# ---- Formatted text (printf's) --------------------------------------------
# A text is begun (tx-begin), parts appended, and taken (as a C string, into
# a buffer, written to a file or emitted as a line); texts nest (a part's
# value may format one of its own).

#tx-top [*] -> [* | text:CBuf]
# The text being made.
word tx-top tx-stk @ tx-n @ 1 - CBuf.[] end

word tx-begin
    tx-stk @ 0 == if tx-stk 64 CBuf.size * ca-alloc ! tx-stk @ 64 CBuf.size * 0 fill-bytes end
    tx-n @ 64 >= if "texts formatted inside each other too deep" l2s-die end
    tx-n tx-n @ 1 + !
    tx-top 0 CBuf.len!
end

#tx-append [*, a:ptr | n:int] -> [*]
word tx-append
    tx-top
    let a n t:CBuf in
        t.len@ n + t.cap@ > if
            t.len@ n + 2 * 64 max
            let c in
                t.data@ if t.data@ c ca-realloc else c ca-alloc end
                t.data!
                c t.cap!
            end
        end
        t.data@ t.len@ + a n memmove
        t.len@ n + t.len!
    end
end

#tx-char [* | c:int] -> [*]
word tx-char
    with c in
        c tx-top drop 1 tx-append
    end
end

#tx-uint [* | u:int] -> [*]
# In decimal, unsigned.
word tx-uint
    dup 10 u< if '0' + tx-char ret end
    dup 10 u/ tx-uint 10 u% '0' + tx-char
end
#tx-int [* | n:int] -> [*]
word tx-int
    dup 0 < if '-' tx-char 0 swap - end
    tx-uint
end
#tx-hex [* | u:any] -> [*]
# In hex (lower case).
word tx-hex
    dup 16 u< if hex_char tx-char ret end
    dup 4 shr tx-hex 15 band hex_char tx-char
end
#tx-cstr [* | s:ptr] -> [*]
# A C string ((null) for 0).
word tx-cstr
    dup 0 == if drop "(null)" tx-append ret end
    dup c-strlen tx-append
end

#tx-string [*] -> [* | s:ptr]
# The text as a C string.
word tx-string
    tx-top
    let t:CBuf in
        t.len@ 1 + ca-alloc
        dup t.data@ t.len@ memmove
        dup t.len@ + 0 u8!
    end
    tx-n tx-n @ 1 - !
end
#tx-into [*, buf:ptr | size:int] -> [* | n:int]
# As snprintf.
word tx-into
    tx-top
    let b s t:CBuf in
        s 0 > if
            b t.data@ t.len@ s 1 - min memmove
            b t.len@ s 1 - min + 0 u8!
        end
        t.len@
    end
    tx-n tx-n @ 1 - !
end
#tx-write [* | f] -> [* | n:int]
# As fprintf (f: 1 stdout, else stderr).
word tx-write
    tx-top
    let f t:CBuf in
        f 1 == if 1 else 2 end t.data@ t.len@ write-all
        t.len@
    end
    tx-n tx-n @ 1 - !
end

# ---- sscanf ----------------------------------------------------------------
# The conversions the form's code uses: %d, %li (with C's prefixes: 0x, 0),
# %c, %N[set] (ranges as a-z), %n, and the format's spaces (any white space,
# none too) and other bytes (themselves).

#c-sscanf [*, s:ptr, fmt:ptr, args ... | n:int] -> [* | count:int]
# (-1: the input ended before the first).
word c-sscanf
    let n in
        n 8 * 8 + ca-alloc
        let args in
            n for
                args r@ 1 - 8 * + swap !
            end
            args
        end
    end
    0 0 0 0 0 0 0 0 0
    let s f args ai count failed width conv ss se d k in 0 with p in
        p s !
        begin
            f u8@ 0 == if break end
            f u8@ c-isspace if
                while p @ u8@ c-isspace do p p @ 1 + ! end
                f 1 + f!
                continue
            end
            f u8@ '%' != if
                p @ u8@ f u8@ != if break end
                p p @ 1 + ! f 1 + f!
                continue
            end
            f 1 + f!
            0 width!
            while f u8@ c-isdigit do width 10 * f u8@ '0' - + width! f 1 + f! end
            while f u8@ 'l' == f u8@ 'h' == or do f 1 + f! end
            f u8@ conv!
            f 1 + f!
            conv 'n' == if
                args ai 8 * + @ p @ s - !
                ai 1 + ai!
                continue
            end
            p @ u8@ 0 == if count 0 == if -1 count! end break end
            conv 'c' == if
                args ai 8 * + @ p @ u8@ u8!
                p p @ 1 + ! ai 1 + ai! count 1 + count!
                continue
            end
            conv 'd' == conv 'i' == or if
                p @ d!
                p @ p conv 'd' == if 10 else 0 end c-strtol
                p @ d == if drop break end
                args ai 8 * + @ swap !
                ai 1 + ai! count 1 + count!
                continue
            end
            conv '[' != if break end
            f ss!
            while f u8@ ']' != do f 1 + f! end
            f se!
            f 1 + f!
            args ai 8 * + @ d!
            0 k!
            while
                width 0 == k width < or if p @ u8@ ss se c-in-set else 0 end
            do
                d k + p @ u8@ u8!
                p p @ 1 + ! k 1 + k!
            end
            k 0 == if break end
            d k + 0 u8!
            ai 1 + ai! count 1 + count!
        again
        args ca-free
        count
    end end
end

#c-in-set [*, c:int, set:ptr | end:ptr] -> [* | flag:flag]
# c is in the set [set, end) (ranges as a-z).
word c-in-set
    let c s e in
        c 0 == if 0 ret end
        while s e < do
            s 2 + e < if s 1 + u8@ '-' == else 0 end if
                c s u8@ >= c s 2 + u8@ <= and if 1 ret end
                s 3 + s!
            else
                s u8@ c == if 1 ret end
                s 1 + s!
            end
        end
        0
    end
end

# ---- the form's structures, made from l2s's --------------------------------

#c-str-of [*, addr:ptr | n:int] -> [* | s:ptr]
# A C string of the bytes (a copy).
word c-str-of
    let a n in
        n 1 + ca-alloc
        dup a n memmove
        dup n + 0 u8!
    end
end

#c-str-of-cstr [* | s:ptr] -> [* | s:ptr]
# A copy of a C string.
word c-str-of-cstr dup c-strlen c-str-of end

#c-zalloc [* | size:int] -> [* | p:ptr]
# Zeroed memory.
word c-zalloc dup ca-get if nip else dup rot 0 fill-bytes end end

#ssa-name [* | entry:Entry] -> [* | s:ptr]
# Its name as a C string.
word ssa-name dup Entry.name@ swap Entry.name_len@ c-str-of end

#ssa-fx [*, entry:Entry | fx:StackEffect] -> [*]
# A StackEffect of the entry's declared (or commented) effect.
word ssa-fx
    let e fx:StackEffect in
        e fx-decl
        fd-c @ fx.comment!
        fd-x @ fx.exact!
        fd-hi @ fx.has_in!
        fd-ho @ fx.has_out!
        fd-in @ fx.in!
        fd-out @ fx.out!
    end
end

#ssa-string [* | k:int] -> [* | s:ptr]
# String literal k's bytes as the C string the form's op holds (a NUL
# as 0xff), after a header of a mark and k (so its label is found again).
word ssa-string
    let k in
        k strings entry text-of
        let a n in
            n 17 + ca-alloc
            let h in
                h 0x5353415f4c495431 !
                h 8 + k !
                h 16 + a n memmove
                h 16 + n + 0 u8!
                h 16 +
            end
            0
            let s i in
                while i n < do
                    s i + u8@ 0 == if s i + 255 u8! end
                    i 1 + i!
                end
                s
            end
        end
    end
end

#ssa-unalias [* | n:int] -> [* | n':int]
# The label n stands for (itself unless merged into a later one).
word ssa-unalias
    0
    let l i in
        while i ssa-nalias @ < do
            ssa-alias @ i SsaAlias.[] SsaAlias.from@ l == if
                ssa-alias @ i SsaAlias.[] SsaAlias.to@ ret
            end
            i 1 + i!
        end
        l
    end
end

#ssa-label [* | n:int] -> [* | s:ptr]
# Label n's name ("L" and the number of the label it stands for;
# not the names --emit-ir shows, which two of l2s's labels can share).
word ssa-label ssa-unalias tx-begin "L" tx-append tx-int tx-string end

#ssa-aliases [*, p:CodeOp | n:int] -> [*]
# The labels of ops p (n of them) that name the place of the label right
# after them (an if's end in an else-chain, at the chain's own end),
# merged into that one.
word ssa-aliases
    let p n in
        ssa-nalias 0 !
        ssa-alias @ dup if ca-free else drop end
        n 1 + SsaAlias.size * ca-alloc ssa-alias swap !
        n 1 -
        let i in
            while i 0 > do
                p i 1 - CodeOp.[]
                let o:CodeOp in
                    o.kind@ 10 == if p i CodeOp.[] CodeOp.kind@ 10 == else 0 end if
                        o.x@
                        let l in
                            l 0 >= l pv-lmc @ < and if pv-lm @ l 8 * + @ else 0 end 0 == if
                                ssa-alias @ ssa-nalias @ SsaAlias.[]
                                dup l SsaAlias.from!
                                p i CodeOp.[] CodeOp.x@ ssa-unalias SsaAlias.to!
                                ssa-nalias ssa-nalias @ 1 + !
                            end
                        end
                    end
                end
                i 1 - i!
            end
        end
    end
end

#ssa-op [*, o:CodeOp | def:Definition] -> [* | flag]
# Op o as the form's, pushed on the definition's body (0: one the form
# does not take).
word ssa-op
    let o:CodeOp def:Definition in
        o.kind@ Op.size c-zalloc
        let k op:Op in
            # (a plain build's marks of the stack cache: the flush before a
            # variadic call's count, and the span of a C call or a word's
            # address, its text read as one op)
            k 4 == k 15 == or k 20 == or k 22 == or k 23 == or if op ca-free 1 ret end
            k 3 == if
                0 op.kind!
                o.z@ 2 == if 1 else 0 end op.lit_kind!
                o.x@ op.data!
            elif k 16 == if
                0 op.kind!
                2 op.lit_kind!
                o.x@ ssa-string op.data!
            elif k 7 == if
                1 op.kind!
                o.x@ o.y@ c-str-of op.data!
            elif k 17 == if
                1 op.kind!
                tx-begin "__wl_" tx-append o.x@ tx-int "_" tx-append o.y@ tx-int tx-string op.data!
            elif k 18 == if
                1 op.kind!
                tx-begin "__with_enter_" tx-append o.x@ tx-int tx-string op.data!
            elif k 19 == if
                1 op.kind!
                "__with_leave" c-str-of op.data!
            elif k 8 == if
                2 op.kind!
                o.x@ ssa-label op.data!
            elif k 9 == if
                3 op.kind!
                o.x@ ssa-label op.data!
            elif k 10 == if
                o.x@ dup ssa-unalias != if op ca-free 1 ret end
                4 op.kind!
                o.x@ ssa-label op.data!
            elif k 11 == k 12 == or if
                k 11 == if 5 else 6 end op.kind!
                o.x@ ssa-label op.data!
                o.y@ ssa-label op.data_end!
                # (N kept with its counter, for its index: 1 more cell)
                o.x@ li-marked? op.lit_kind!
            elif k 13 == k 27 == or if
                7 op.kind!
                k 27 == if 1 else 0 end op.lit_kind!
            elif k 28 == if
                17 op.kind!
                o.y@ ssa-label op.data!
            elif k 29 == if
                # (the cells of the for loops a ret leaves)
                o.y@ 0 == if op ca-free 1 ret end
                7 op.kind!
                o.y@ 1 - op.lit_kind!
            elif k 14 == if
                11 op.kind!
            else
                op ca-free 0 ret
            end
            def.body.addr op Op.size vec-push-agg
            op ca-free
            1
        end
    end
end

# ---- code l2s writes as text, as the form's ops ----------------------------
# A list literal's [ and ] and a word's address are text in l2s's ops (with
# labels and the push of rax between): the text read back, as the
# form's OP_LIST_BEGIN, OP_LIST_END and OP_WORD_PTR.

#ssa-list-begin? [*, a:ptr | n:int] -> [*, a':ptr, n':int | flag:flag]
# The text starts with a list literal's [ (skipped).
word ssa-list-begin?
    over over
    "    ; list begin\n    lea r11, [rel list_capture_sp]\n    cmp qword [rel l2_tls_on], 0\n    db 0x74, 0x09\n    mov r11, [gs:16]\n    mov rax, [r11]\n    mov [r11 + rax*8 + 8], r12\n    inc rax\n    mov [r11], rax\n"
    let pa pn in
        pa pn starts_with? if pn - swap pn + swap 1 else 0 end
    end
end

# the texts of a list literal's ]: before its loop, its loop, after it
word ssa-le-a
    "    ; list end\n    lea r11, [rel list_capture_sp]\n    cmp qword [rel l2_tls_on], 0\n    db 0x74, 0x09\n    mov r11, [gs:16]\n    mov rax, [r11]\n    dec rax\n    mov [r11], rax\n    mov rbx, [r11 + rax*8 + 8]\n    mov rcx, rbx\n    sub rcx, r12\n    shr rcx, 3\n    push rcx\n    mov rsi, rcx\n    inc rsi\n    shl rsi, 3\n    xor rdi, rdi\n    mov rdx, 3\n    mov r10, 34\n    mov r8, -1\n    xor r9, r9\n    mov rax, 9\n    syscall\n    pop rdx\n    mov [rax], rdx\n    xor rcx, rcx\n"
end
word ssa-le-b
    "\n    mov r8, rdx\n    dec r8\n    sub r8, rcx\n    shl r8, 3\n    mov r9, [r12 + r8]\n    mov [rax + 8 + rcx*8], r9\n    inc rcx\n"
end

#ssa-text [* | o:CodeOp] -> [*, a:ptr | n:int]
# A text op's text.
word ssa-text dup CodeOp.x@ code + swap CodeOp.y@ end

#ssa-list-end? [*, p:CodeOp, i:int, n:int, a:ptr | n':int] -> [* | flag:flag]
# The text (a n') ends ops p's i'th, and a list
# literal's ] is it and the ops after (its loop's labels and jump, the
# push of the list).
word ssa-list-end?
    let p i n a m in
        a m ssa-le-a s= not if 0 ret end
        i 6 + n >= if 0 ret end
        p i CodeOp.[]
        let o in
            o 1 CodeOp.[] CodeOp.kind@ 10 != if 0 ret end
            o 2 CodeOp.[] CodeOp.kind@ 0 != if 0 ret end
            o 3 CodeOp.[] CodeOp.kind@ 9 != if 0 ret end
            o 4 CodeOp.[] CodeOp.kind@ 10 != if 0 ret end
            o 5 CodeOp.[] CodeOp.kind@ 0 != if 0 ret end
            o 6 CodeOp.[] CodeOp.kind@ 1 != if 0 ret end
            o 1 CodeOp.[] CodeOp.x@ o 3 CodeOp.[] CodeOp.x@ != if 0 ret end
            o 5 CodeOp.[] ssa-text "    mov r12, rbx\n" s= not if 0 ret end
            o 2 CodeOp.[] ssa-text
            let b bn in
                b bn "    cmp rcx, rdx\n    je " starts_with? not if 0 ret end
                # (the je's label: up to the line's end)
                24
                let k in
                    while k bn < if b k + u8@ '\n' != else 0 end do k 1 + k! end
                    b k + bn k - ssa-le-b s=
                end
            end
        end
    end
end

#ssa-hex-value [* | c:int] -> [* | v:int]
# A lower case hex digit's value, -1 for another byte.
word ssa-hex-value
    dup '0' >= over '9' <= and if '0' - ret end
    dup 'a' >= over 'f' <= and if 'a' - 10 + ret end
    drop -1
end

#ssa-label-word [*, a:ptr | n:int] -> [* | entry:Entry]
# entry, or 0: the word a label (w_ and its name mangled) names.
word ssa-label-word
    let a n in
        a n "w_" starts_with? not if 0 ret end
        a 2 + a! n 2 - n!
        # (each _ and two hex digits as its byte, else the label as it is)
        n 1 + ca-alloc 0 0
        let s k j in
            while j n < do
                a j + u8@ '_' == j 2 + n < and if
                    a j + 1 + u8@ ssa-hex-value a j + 2 + u8@ ssa-hex-value
                    let h l in
                        h 0 >= l 0 >= and if
                            s k + h 4 shl l bor u8!
                            k 1 + k! j 3 + j!
                        else
                            s k + '_' u8! k 1 + k! j 1 + j!
                        end
                    end
                else
                    s k + a j + u8@ u8! k 1 + k! j 1 + j!
                end
            end
            # (the decoded name's word when it has a label of its own: a
            # const or an extern of that name is not the label's)
            s k find-name
            dup if dup label-clash-entry? not if drop 0 end end
            dup 0 == if drop a n find-name end
            s ca-free
        end
    end
end

#ssa-push-kind [*, kind:int | def:Definition] -> [* | op:Op]
# An op of the kind pushed on the definition's body (its
# data set after).
word ssa-push-kind
    let k def:Definition in
        Op.size c-zalloc
        dup k Op.kind!
        def.body.addr over Op.size vec-push-agg
        ca-free
        def.body.data@ def.body.len@ 1 - Op.size * +
    end
end

#ssa-ext-note [*, start:int | entry:Entry] -> [*]
# A C call written as text since start, noted (with the
# count of a variadic call's extra arguments, which l2s's ops do not keep).
word ssa-ext-note
    let s e:Entry in
        ssa-next @ ssa-extcap @ >= if
            ssa-extcap @ 2 * 64 max
            let c in
                ssa-ext @ if ssa-ext @ c ExtCall.size * ca-realloc else c ExtCall.size * ca-alloc end
                ssa-ext swap !
                ssa-extcap c !
            end
        end
        ssa-ext @ ssa-next @ ExtCall.[]
        let r:ExtCall in
            s r.start!
            on @ s - r.len!
            e r.entry!
            e.body@ ExternSig.variadic@ if lit-val @ else -1 end r.nargs!
            code s + on @ s - c-str-of r.text!
            # (its result pushed: the text ended by the push's op)
            rc-mark @ on @ == r.pushed!
        end
        ssa-next ssa-next @ 1 + !
    end
end

#ssa-ext-at [*, a:ptr | n:int] -> [* | rec:ExtCall]
# rec, or 0: the C call noted whose text the text (a n) starts with,
# where it was written.
word ssa-ext-at
    let a n in
        ssa-next @
        let i in
            while i 0 > do
                i 1 - i!
                ssa-ext @ i ExtCall.[]
                let r:ExtCall in
                    code r.start@ + a == r.len@ n <= and if
                        a r.len@ r.text@ r.len@ s= if r ret end
                    end
                end
            end
        end
        0
    end
end

#ssa-text-ops [*, p:CodeOp, i:int, n:int | def:Definition] -> [* | i':int]
# The text op p's i'th (and the ops after it it takes) as
# the form's ops, the index of the next; -1 for text it does not take.
word ssa-text-ops
    let p i n def in
        p i CodeOp.[] ssa-text
        with a m in
            # (text split only by a C call's save of the stacks (an op of
            # its own, no text at the parse): one text)
            while i 2 + n < if p i 1 + CodeOp.[] CodeOp.kind@ 21 == p i 2 + CodeOp.[] CodeOp.kind@ 0 == and else 0 end
                  if p i 2 + CodeOp.[] CodeOp.x@ code + a @ m @ + == else 0 end do
                m m @ p i 2 + CodeOp.[] CodeOp.y@ + !
                i 2 + i!
            end
            # (a match clause's drop of the cell, its form's own)
            ssa-mdrop @ if
                a m ssa-mdrop @ 8 == if "    add r12, 8\n" else "    add r12, 16\n" end ssa-eat-at not if -1 ret end
                ssa-mdrop 0 !
            end
            begin
                m @ 0 == if i 1 + ret end
                a @ m @ ssa-list-begin? if
                    m swap ! a swap !
                    9 def ssa-push-kind drop
                    continue
                end
                drop drop
                p i n a @ m @ ssa-list-end? if
                    10 def ssa-push-kind drop
                    i 7 + ret
                end
                # (a C function's call)
                a @ m @ ssa-ext-at
                dup if
                    let r:ExtCall in
                        r.nargs@ 0 >= if
                            0 def ssa-push-kind r.nargs@ Op.data!
                        end
                        1 def ssa-push-kind r.entry@ ssa-name Op.data!
                        a a @ r.len@ + ! m m @ r.len@ - !
                        # (the push of its result: the op after the text)
                        r.pushed@ if
                            m @ 0 != if -1 ret end
                            i 1 + n < if p i 1 + CodeOp.[] CodeOp.kind@ 1 == else 0 end not if -1 ret end
                            i 2 + ret
                        end
                    end
                    continue
                end
                drop
                # (a word's address as a plain build writes it: the push
                # in the text, the label after its comment)
                a @ m @ ssa-label-push
                dup if
                    let e:Entry in
                        e 1 == if drop drop -1 ret end
                        14 def ssa-push-kind e ssa-name Op.data!
                    end
                    m swap ! a swap !
                    continue
                end
                drop drop drop
                a m ssa-bss
                ?ret
                dup if 8 def ssa-push-kind swap Op.data! continue end
                drop
                a m def ssa-user-label if continue end
                # (a call written as text: of a word defined later than it)
                a @ m @ "    call w_" starts_with? if
                    9
                    let j in
                        while j m @ < if a @ j + u8@ '\n' != else 0 end do j 1 + j! end
                        j m @ < if
                            a @ 9 + j 9 - ssa-label-word
                            let e:Entry in
                                e 0 == if -1 ret end
                                e.flags@ 0x20000 band if -1 ret end
                                1 def ssa-push-kind e ssa-name Op.data!
                            end
                            a a @ j + 1 + ! m m @ j - 1 - !
                            continue
                        end
                    end
                end
                # (a word's address: the whole text, the push of it next)
                a @ m @ "    lea rax, [rel " starts_with? m @ 19 > and if
                    a @ m @ + 2 - u8@ ']' == a @ m @ + 1 - u8@ '\n' == and
                    i 1 + n < if p i 1 + CodeOp.[] CodeOp.kind@ 1 == else 0 end and if
                        a @ 18 + m @ 20 - ssa-label-word
                        let e:Entry in
                            e 0 == if -1 ret end
                            # (a C function's address: l2s's code of it its own)
                            e.flags@ 0x20000 band if -1 ret end
                            14 def ssa-push-kind e ssa-name Op.data!
                            i 2 + ret
                        end
                    end
                end
                -1 ret
            again
        end
    end
end

# ---- a match, a { } list, a label and a goto, as the form's ops ------------
# A match's tests are text, between ops: l2s's record of the match (see
# l2s.sl's mn-begin), named by an op of kind 24 before them, gives the
# form's MatchSpec, and its tests are skipped, up to each clause's label (its
# body, the cell dropped first: the drop's text skipped too) and from the
# label of the next clause's tests.

inline :asm ssa-mstk [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1db8] } ;    # the records of the matches open (64 at most)
inline :asm ssa-mn [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1dc0] } ;      # how many
inline :asm ssa-mskip [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1dc8] } ;   # the innermost's tests are skipped
inline :asm ssa-mdrop [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1dd0] } ;   # the bytes the drop of a clause's cell takes (the text next starts with it)

inline :asm ssa-mguard [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1dd8] } ;  # the clause (its record's) whose guard is read
inline :asm ssa-mgcopy [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1de0] } ;  # the ops of the copy of the cell before it left (a text and a push for each cell)
inline :asm ssa-mgstart [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1de8] } ; # where its ops start in the definition's body

#ssa-mtop [*] -> [* | rec:MatchNote]
# The innermost match's record.
word ssa-mtop ssa-mstk @ ssa-mn @ 1 - 8 * + @ end

#ssa-mclause? [*, l | nx:flag] -> [* | clause:ClauseNote]
# clause, or 0: the innermost match's clause (its record's) the label of
# whose tests' end (nx: of the next clause's tests) is label l.
word ssa-mclause?
    ssa-mtop
    let l nx r:MatchNote in
        r.count@ for
            r r.count@ r@ - mn-clause-at
            dup nx if ClauseNote.next@ else ClauseNote.hit@ end l == if ret end
            drop
        end
        0
    end
end

#ssa-match-spec [* | rec:MatchNote] -> [* | spec:MatchSpec]
# spec, or 0: the MatchSpec of a match's record (0: the form does not
# take it).
word ssa-match-spec
    let r:MatchNote in
        r.unfit@ if 0 ret end
        r.cells@ 1 < r.cells@ 2 > or if 0 ret end
        r.count@
        let nc in
            nc 0 == if 0 ret end
            MatchSpec.size c-zalloc nc 1 + MatchClause.size * c-zalloc 0 0
            let spec:MatchSpec cl:MatchClause k c in
                cl spec.clauses!
                while c nc < do
                    r c mn-clause-at
                    let q:ClauseNote in
                        q.count@ 0 == if 0 ret end
                        # (a plain build's jump table kept its place there)
                        0 q.first!
                        # (_: the default, alone and the last clause)
                        0 q.count@ for q.tests@ r@ 1 - TestNote.[] TestNote.kind@ 4 == or end if
                            q.count@ 1 != c nc 1 - != or if 0 ret end
                            q.hit@ ssa-label spec.default_label!
                        else
                            cl k MatchClause.[] q.count@ dup MatchTest.size * c-zalloc
                            let mc:MatchClause nt ts:MatchTest in
                                ts q.tests@ nt MatchTest.size * memmove
                                nt for
                                    ts r@ 1 - MatchTest.[]
                                    let t:MatchTest in
                                        t.kind@ 2 == if t.str@ as int ssa-string t.str! end
                                    end
                                end
                                ts mc.tests! nt mc.n!
                                q.hit@ ssa-label mc.label!
                                mc as int q.first!
                            end
                            k 1 + k!
                        end
                    end
                    c 1 + c!
                end
                k spec.len! k spec.cap!
                r.done@ ssa-label spec.end_label!
                r.cells@ 2 == spec.is_str!
                spec
            end
        end
    end
end

#ssa-match-op [*, o:CodeOp | def:Definition] -> [* | r:int]
# Op o of a match (1: taken, 0: not one, -1: the form does not
# take it).
word ssa-match-op
    let o:CodeOp def:Definition in
        o.kind@
        let k in
            ssa-mdrop @ if
                k 0 != if -1 ret end
                0 ret
            end
            # (a guard: the copy of the cell skipped, its ops up to its
            # branch to the next clause's tests the clause's guard, and the
            # clause's label after it)
            ssa-mgcopy @ if
                ssa-mgcopy @ 2 % 0 == if
                    k 0 != if -1 ret end
                    o ssa-text ssa-mtop MatchNote.cells@ 2 == if "    mov rax, [r12 + 8]\n" else "    mov rax, [r12]\n" end s= not if -1 ret end
                else
                    k 1 != if -1 ret end
                end
                ssa-mgcopy ssa-mgcopy @ 1 - !
                ssa-mgcopy @ 0 == if ssa-mgstart def.body.len@ ! end
                1 ret
            end
            ssa-mguard @ if
                k 24 == if -1 ret end
                k 8 == if o.z@ 0 != o.x@ ssa-mguard @ ClauseNote.next@ == and else 0 end if
                    ssa-mguard @
                    let q:ClauseNote in
                        OpVec.size c-zalloc
                        let g:OpVec in
                            g vec-init
                            def.body.data@ ssa-mgstart @ Op.size * +
                            def.body.len@ ssa-mgstart @ -
                            for g over Op.size vec-push-agg Op.size + end drop
                            ssa-mgstart @ def.body.len!
                            q.first@ as ptr g MatchClause.guard!
                        end
                        4 def ssa-push-kind q.hit@ ssa-label Op.data!
                    end
                    ssa-mguard 0 !
                    ssa-mdrop ssa-mtop MatchNote.cells@ 8 * !
                    1 ret
                end
                0 ret
            end
            ssa-mskip @ if
                k 10 == if
                    o.x@ 0 ssa-mclause?
                    dup if
                        let q:ClauseNote in
                            ssa-mskip 0 !
                            q.guarded@ if
                                q.first@ 0 == if -1 ret end
                                ssa-mguard q ! ssa-mgcopy ssa-mtop MatchNote.cells@ 2 * !
                                1 ret
                            end
                        end
                        o def ssa-op not if -1 ret end
                        ssa-mdrop ssa-mtop MatchNote.cells@ 8 * !
                        1 ret
                    end
                    drop
                    o.x@ ssa-mtop MatchNote.done@ == if
                        ssa-mskip 0 !
                        o def ssa-op not if -1 ret end
                        ssa-mn ssa-mn @ 1 - !
                        1 ret
                    end
                end
                k 24 == if -1 ret end
                1 ret
            end
            k 24 == if
                o.x@ ssa-match-spec
                dup 0 == if drop -1 ret end
                15 def ssa-push-kind swap Op.data!
                ssa-mn @ 64 >= if -1 ret end
                ssa-mstk @ 0 == if ssa-mstk 64 8 * ca-alloc ! end
                ssa-mstk @ ssa-mn @ 8 * + o.x@ !
                ssa-mn ssa-mn @ 1 + !
                ssa-mskip 1 !
                1 ret
            end
            k 10 == ssa-mn @ 0 > and if
                o.x@ 1 ssa-mclause? if ssa-mskip 1 ! 1 ret end
            end
            # (a clause's jump to the match's end: the form's leave before it)
            k 9 == ssa-mn @ 0 > and if
                o.x@ ssa-mtop MatchNote.done@ == if 16 def ssa-push-kind drop end
            end
            0
        end
    end
end

#ssa-eat-at [*, pa:ptr, pm:ptr, s:ptr | n:int] -> [* | flag:flag]
# The text (a and m at pa and pm) past s, when it
# starts with it.
word ssa-eat-at
    let pa pm s n in
        pa @ pm @ s n starts_with? if
            pa dup @ n + ! pm dup @ n - ! 1
        else
            0
        end
    end
end

#ssa-dec-at [*, pa:ptr | pm:ptr] -> [*, v | flag:flag]
# The decimal number the text starts with, read.
word ssa-dec-at
    0 0 0
    let pa pm v neg j in
        pa @ pm @
        let a m in
            m 0 > if a u8@ '-' == else 0 end if 1 neg! 1 j! end
            j
            let j0 in
                while j m < if a j + u8@ dup '0' >= swap '9' <= and else 0 end do
                    v 10 * a j + u8@ '0' - + v!
                    j 1 + j!
                end
                j j0 == if 0 0 ret end
            end
            pa a j + ! pm m j - !
            neg if 0 v - else v end 1
        end
    end
end

#ssa-bss [*, pa:ptr | pm:ptr] -> [* | r]
# A { } list's text (l2s.sl's compile-bss-list) read as the
# form's BssList (0: not one, -1: not as l2s writes it).
word ssa-bss
    0 0 0 0
    let pa pm k size vals nv in
        pa pm "    ; bss list literal\n    lea rax, [rel bss_list_" ssa-eat-at not if 0 ret end
        pa pm ssa-dec-at not if drop -1 ret end k!
        pa pm "]\n    mov qword [rax], " ssa-eat-at not if -1 ret end
        pa pm ssa-dec-at not if drop -1 ret end size!
        pa pm "\n" ssa-eat-at not if -1 ret end
        size 0 < size 4096 > or if -1 ret end
        size 1 max 8 * ca-alloc vals!
        begin
            pa pm "    sub r12, 8\n    mov [r12], rax\n" ssa-eat-at if break end
            nv size >= if -1 ret end
            pa pm "    mov r11, " ssa-eat-at if
                pa pm ssa-dec-at not if drop -1 ret end
                pa pm "\n    mov qword [rax + " ssa-eat-at not if drop -1 ret end
                pa pm ssa-dec-at not if drop drop -1 ret end
                nv 1 + 8 * != if drop -1 ret end
                pa pm "], r11\n" ssa-eat-at not if drop -1 ret end
            else
                pa pm "    mov qword [rax + " ssa-eat-at not if -1 ret end
                pa pm ssa-dec-at not if drop -1 ret end
                nv 1 + 8 * != if -1 ret end
                pa pm "], " ssa-eat-at not if -1 ret end
                pa pm ssa-dec-at not if drop -1 ret end
                pa pm "\n" ssa-eat-at not if drop -1 ret end
            end
            vals nv 8 * + swap !
            nv 1 + nv!
        again
        BssList.size c-zalloc
        let bss:BssList in
            size bss.size! nv bss.n! vals bss.values!
            # (its storage l2s's, made for the list)
            tx-begin "bss_list_" tx-append k tx-int tx-string bss.label!
            bss
        end
    end
end

#ssa-lab-char? [* | c:int] -> [* | flag:flag]
# A byte of a label.
word ssa-lab-char?
    dup '_' == over 'a' >= 2 pick 'z' <= and or over 'A' >= 2 pick 'Z' <= and or swap dup '0' >= swap '9' <= and or
end

#ssa-user-label [*, pa:ptr, pm:ptr | def:Definition] -> [* | r:int]
# A label of the definition (label NAME) or a goto (goto
# NAME) as l2s writes it, read as the form's label or jump (1), else 0.
word ssa-user-label
    let pa pm def in
        pa @ pm @
        let a m in
            a m "L_" starts_with? if
                0
                let j in
                    while j m < if a j + u8@ ssa-lab-char? else 0 end do j 1 + j! end
                    j 2 + m <= if a j + u8@ ':' == a j + 1 + u8@ '\n' == and else 0 end if
                        4 def ssa-push-kind a j c-str-of Op.data!
                        pa a j + 2 + ! pm m j - 2 - !
                        1 ret
                    end
                end
            end
            a m "    jmp L_" starts_with? if
                8
                let j in
                    while j m < if a j + u8@ ssa-lab-char? else 0 end do j 1 + j! end
                    j m < if a j + u8@ '\n' == else 0 end if
                        3 def ssa-push-kind a 8 + j 8 - c-str-of Op.data!
                        pa a j + 1 + ! pm m j - 1 - !
                        1 ret
                    end
                end
            end
            0
        end
    end
end

#ssa-label-push [*, a:ptr | n:int] -> [*, a':ptr, n':int | e]
# a n 0, or a' n' e: the text starts with a plain build's push of a
# label ("; push L", sub r12, lea of L, the store), skipped; e the word it
# names, or 1 for a C function's or a label no word has.
word ssa-label-push
    over over "    ; push " starts_with? not if 0 ret end
    over over
    let a n a0 n0 in
        a 11 + a! n 11 - n!
        0
        let l in
            while l n < if a l + u8@ '\n' != else 0 end do l 1 + l! end
            l 0 == l n >= or if a0 n0 0 ret end
            a l + 1 + n l - 1 -
            let b bn in
                b bn "    sub r12, 8\n    lea rax, [rel " starts_with? not if a0 n0 0 ret end
                b 33 + b! bn 33 - bn!
                bn l 21 + < if a0 n0 0 ret end
                b l a l streq not if a0 n0 0 ret end
                b l + bn l - "]\n    mov [r12], rax\n" starts_with? not if a0 n0 0 ret end
                b l + 21 + bn l - 21 -
                a l ssa-label-word
                let e:Entry in
                    e 0 == if 1 ret end
                    # (a C function's address: l2s's code of it its own)
                    e.flags@ 0x20000 band if 1 ret end
                    e
                end
            end
        end
    end
end

# ---- --coverage: the points of a plain build, as calls of :asm words ------
# Each point is the text l2s's own code writes for the op (rc-emit-cov),
# made when the definition is: an op calling an :asm word of that text and
# no cells, which the form keeps (it writes memory) and never merges with
# another (each its own word).

#ssa-cov-point [*, o:CodeOp | place] -> [* | after]
# The point rc-emit-cov writes with op o, written to the output; whether
# it goes after the op (a label's, which a jump reaches).
word ssa-cov-point
    over CodeOp.kind@
    let o:CodeOp pl k in
        k 0 == if
            o.y@ 0 == o.x@ -7 == o.x@ -8 == or and if
                o.x@ pl cov-guard-point 0 ret
            end
        end
        k 10 == if pt-blocks @ pt-block! end
        cv-n @
        let n0 in
            k 4 == k 5 == or k 15 == or k 20 == or k 21 == or k 23 == or not if
                pl cov-point
            end
            pl 7 band 2 == if n0 cov-match-begin end
        end
        k 8 == if pt-blocks @ pt-block! end
        k 10 ==
    end
end

#ssa-cov-tail? [* | o:CodeOp] -> [* | flag:flag]
# Op o (op rc-ei of the ops rc-ep) is a call rc-call writes as a jump.
word ssa-cov-tail?
    dup CodeOp.kind@ 7 != if drop 0 ret end
    rc-res
    let e:Entry in
        e 0 == if 0 ret end
        e rc-flag-inline? if
            e rc-copying? not if e rc-inline-ok? else 0 end if 0 ret end
        end
        e.kind@ 0 == if e rc-asm-inline? else 0 end if 0 ret end
        e rc-qcall? if 0 ret end
        e rc-auto-inline? if 0 ret end
        e dict == if 0 ret end
        e rc-word-kind? rc-tail? and
    end
end

#ssa-cov-plan [* | entry:Entry] -> [* | table:CovText]
# The points of the definition's ops: a CovText an op.
word ssa-cov-plan
    dup rc-rec dup CodeOps.at@ swap CodeOps.count@
    cv-emw @ cv-def @ cv-file @ cv-line @
    let e:Entry p n ow od of ol in
        # (the words rc-emit-ops gives points (see there), and the inline
        # words, whose copies the form makes from these ops: l2s's own
        # code copies them with the caller's)
        e.kind@ dup 0 == swap 2 == or
        e.flags@ 0x200010 band 0 == and if e else 0 end
        cv-emw swap ! cv-def 0 ! 0 pt-block!
        rc-ep @ rc-en @ rc-ei @ rc-dep @
        e rc-dl-slot @ n 1 max CovText.size * c-zalloc 0
        let sp sn si sd pl t:CovText i in
            # (an inline word's ops copied: no call in it a jump)
            rc-ep p ! rc-en n ! rc-dep e rc-flag-inline? !
            while i n < do
                on @ t i CovText.[]
                let o0 r:CovText in
                    p i CodeOp.[] pl dup if i 8 * + @ end ssa-cov-point
                    r.after!
                    on @ o0 > if
                        obuf @ o0 + on @ o0 - c-str-of r.text!
                        on o0 !
                    end
                    # (a call l2s's code makes a jump, the return right
                    # after it skipped: no point of the return)
                    rc-ei i !
                    i 1 + n < if p i 1 + CodeOp.[] CodeOp.kind@ 14 == else 0 end if
                        p i CodeOp.[] ssa-cov-tail? if i 1 + i! end
                    end
                end
                i 1 + i!
            end
            cv-emw ow ! cv-def od ! cv-file of ! cv-line ol !
            rc-ep sp ! rc-en sn ! rc-ei si ! rc-dep sd !
            t
        end
    end
end

#ssa-cov-op [*, text:ptr | def:Definition] -> [*]
# A call of an :asm word of the text and no cells pushed on the
# definition's body.
word ssa-cov-op
    swap ssa-cov-word
    let def nm in
        1 def ssa-push-kind nm Op.data!
    end
end

#ssa-cov-word [* | text:ptr] -> [* | name:ptr]
# An :asm word of the text and no cells, its name.
word ssa-cov-word
    let s in
        tx-begin "__l2s_cov_" tx-append s tx-hex tx-string
        AsmDefinition.size c-zalloc Word.size c-zalloc
        let nm a:AsmDefinition w:Word in
            nm a.name!
            s a.body!
            1 a.inline_def!
            a.fx.addr
            let fx:StackEffect in
                1 fx.exact!
                1 fx.has_in!
                1 fx.has_out!
            end
            nm w.name!
            a w.asm_def!
            1 w.inline_def!
            ssa-dict @ nm w strmap_set
            nm
        end
    end
end

#ssa-loc-stamp [*, def:Definition, from | place] -> [*]
# The place given to the definition's ops from the cell from's count on,
# the count set to all of them.
word ssa-loc-stamp
    # (--crash-handler's notes: see l2s_crash.sl)
    crl-on? if 0 crl-pack end
    let def:Definition fr pl in
        def.body.data@ def.body.len@
        let b n in
            fr @
            let k in
                while k n < do
                    b k Op.size * + pl Op.loc!
                    k 1 + k!
                end
            end
            fr n !
        end
    end
end

#ssa-cov-join [*, table:CovText, from:int | to:int] -> [* | text:ptr]
# The points of ops from up to to as one text (0: none), taken.
word ssa-cov-join
    0
    let t:CovText a b n in
        tx-begin
        while a b < do
            t a CovText.[]
            let r:CovText in
                r.text@ if r.text@ tx-cstr 0 r.text! n 1 + n! end
            end
            a 1 + a!
        end
        tx-string
        n 0 == if ca-free 0 end
    end
end

#ssa-cov-flush [*, table:CovText, from:int, to:int, def:Definition | before:int] -> [*]
# The points of ops from up to to not yet pushed, pushed (before: only
# those that go before their ops).
word ssa-cov-flush
    let t:CovText a b def pre in
        while a b < do
            t a CovText.[]
            let r:CovText in
                pre r.after@ and not if
                    r.text@ dup if def ssa-cov-op 0 r.text! else drop end
                end
            end
            a 1 + a!
        end
    end
end

# ---- the lines of -O3 --profile's builds, and --profile-use ---------------
#
# An -O3 --profile build's code has the key of its source line before it
# (";@ KEY", see ssa-annot-text), which frame-table makes the table
# __l2_prof_lines: where each line's code starts.  The program writes it
# into l2prof.out before the samples, so --profile-use FILE reads there how
# often each line ran, whatever became of the program since.  A line's key
# is a hash of its file's name, its text and how many lines above it have
# the same text: lines added or taken out elsewhere leave it as it is.

#line-keys-make [* | file:File] -> [* | keys]
# The key of each line of the file, by its number (the first 1; 0: how many).
word line-keys-make
    dup File.path@ dup c-strlen
    let f:File nm nn in
        # (the name without its directories)
        nn while dup 0 > if dup 1 - nm + u8@ '/' != else 0 end do 1 - end
        0xcbf29ce484222325 nm 2 pick + nn 3 pick - fnv-bytes nip
        f.start@ f.end@ 1
        let h0 p e n in
            p while dup e < do dup u8@ '\n' == if n 1 + n! end 1 + end drop
            16 while dup n 2 * < do 2 * end
            n 1 + 8 * c-zalloc over KeySlot.size * c-zalloc 1
            let cap keys tab ln in
                keys n !
                while ln n <= do
                    p while dup e < if dup u8@ '\n' != else 0 end do 1 + end
                    let q in
                        h0 p q trim-span over - fnv-bytes
                        let h in
                            h dup 29 shr bxor cap 1 - band
                            while dup tab swap KeySlot.[] dup KeySlot.seen@ 0 != swap KeySlot.hash@ h != and do 1 + cap 1 - band end
                            tab swap KeySlot.[] dup h KeySlot.hash!
                            dup KeySlot.seen@ 1 + tuck KeySlot.seen!
                            h swap 0x9e3779b97f4a7c15 * bxor
                            dup 32 shr bxor 0xd6e8feb86659fd93 * dup 32 shr bxor
                            0x3fffffffffffffff band 1 bor
                            keys ln 8 * + swap !
                        end
                        q 1 + p!
                    end
                    ln 1 + ln!
                end
                tab ca-free
                keys
            end
        end
    end
end

#place-key [* | place] -> [* | key:int]
# The key of the place's line (0: none).
word place-key
    dup 7 band dup 1 == swap 4 == or if drop 0 ret end
    dup 47 shr swap 1 47 shl 1 - band -8 band as File
    let ln f:File in
        f 0 == ln 0 == or if 0 ret end
        # (the files' keys: a list of file and keys, the last one read first)
        g_ir_pk @
        while dup if dup FileKeys.file@ f != else 0 end do FileKeys.next@ end
        dup 0 == if
            drop FileKeys.size c-zalloc
            dup g_ir_pk @ FileKeys.next! dup f FileKeys.file! dup f line-keys-make FileKeys.keys!
            g_ir_pk over !
        end
        FileKeys.keys@
        dup @ ln < if drop 0 ret end
        ln 8 * + @
    end
end

#pgo-header? [*, a:ptr | n:int] -> [* | flag:flag]
# The bytes are a profile with its program's lines.
word pgo-header?
    let a:ProfHead n in
        n ProfHead.size < if 0 ret end
        a.magic@ 0x0300464f5250324c != if 0 ret end
        a.rows@ dup 0 > swap LineRow.size * ProfHead.size + n <= and
    end
end

#pgo-row [* | addr:ptr] -> [* | key]
# The line whose code the address is in (0: none).
word pgo-row
    opt-pgo @ Text.at@ dup ProfHead.rows@ swap ProfHead.size + as LineRow
    let x n p:LineRow in
        0 n
        let lo hi in
            while lo hi < do
                lo hi + 2 /
                dup p swap LineRow.[] LineRow.at@ x <= if 1 + lo! else hi! end
            end
            lo if p lo 1 - LineRow.[] LineRow.key@ else 0 end
        end
    end
end

#pgo-slot [* | key] -> [* | rec:LineCount]
# The key's record.
word pgo-slot
    let key in
        key g_ir_pgo_cap @ 1 - band
        while dup g_ir_pgo @ swap LineCount.[] LineCount.key@ dup 0 != swap key != and do 1 + g_ir_pgo_cap @ 1 - band end
        g_ir_pgo @ swap LineCount.[]
    end
end

#pgo-load [*] -> [*]
# The samples counted by line (once).
word pgo-load
    g_ir_pgo @ if ret end
    opt-pgo @ text-of
    let a:ProfHead n in
        16 while dup a.rows@ 2 * < do 2 * end
        g_ir_pgo_cap over ! LineCount.size * c-zalloc g_ir_pgo swap !
        # (every line with code has a record)
        a.rows@ for
            a ProfHead.size + as LineRow r@ 1 - LineRow.[] LineRow.key@ dup if dup pgo-slot swap LineCount.key! else drop end
        end
        a.rows@ 2 * 4 + n 8 /
        let i cells in
            while i cells < do
                a i 8 * + @ 0xffffffff band 0
                let m k in
                    m 0 == i 1 + m + cells > or if ret end
                    g_ir_pgo_n g_ir_pgo_n @ 1 + !
                    while k m < do
                        # (a return address: the call before it)
                        a i 1 + k + 8 * + @ k 0 != - pgo-row
                        dup if
                            pgo-slot
                            let r:LineCount in
                                k 0 == if r.own@ 1 + r.own! end
                                r.last@ g_ir_pgo_n @ != if
                                    r.within@ 1 + r.within! g_ir_pgo_n @ r.last!
                                end
                            end
                        else drop end
                        k 1 + k!
                    end
                    i 1 + m + i!
                end
            end
        end
    end
end

#pgo-count [*, place | own:flag] -> [* | n:int]
# The samples in the line's own code, or in it or a word called from it;
# -1: the profile's program had no code of the line.
word pgo-count
    pgo-load
    swap place-key dup 0 == if 2drop -1 ret end
    pgo-slot dup LineCount.key@ 0 == if 2drop -1 ret end
    swap if LineCount.own@ else LineCount.within@ end
end

#pgo-def-share [* | def:Definition] -> [* | n:int]
# The samples in the definition's lines (each once), kept in it.
word pgo-def-share
    let d:Definition in
        d.l2s_share@ dup if 1 - ret end drop
        d.body.data@ d.body.len@ 0 0 
        let p n i last in 0 with sum in
            while i n < do
                p i Op.[] Op.loc@
                let pl in
                    pl last != if
                        pl last!
                        # (a line met before is left out: its record marked
                        # with the definition)
                        pl place-key dup if pgo-slot dup LineCount.key@ else 0 end
                        if
                            dup LineCount.last@ d as int != if dup d as int LineCount.last! sum over LineCount.own@ sum @ + ! end
                        end
                        drop
                    end
                end
                i 1 + i!
            end
            sum @ 1 + d.l2s_share!
            sum @
        end end
    end
end

# ---- --annotate-asm: the source line of the code, from the ops' places --

#ssa-line-of [*, file:File | line] -> [*, addr | n]
# The text of the file's line (1 the first), without its newline.
word ssa-line-of
    let f:File ln in
        f.start@ 1
        g_ir_lf @ f == g_ir_ll @ ln <= and if drop drop g_ir_lp @ g_ir_ll @ end
        let p k in
            while k ln < if p f.end@ < else 0 end do
                p u8@ '\n' == if k 1 + k! end
                p 1 + p!
            end
            g_ir_lf f ! g_ir_ll k ! g_ir_lp p !
            p
            while dup f.end@ < if dup u8@ '\n' != else 0 end do 1 + end
            p - p swap
        end
    end
end

#tx-path [* | file] -> [*]
# The file's path added to the text: from the working directory when it is
# under it.
word tx-path
    g_ir_cwd @ 0 == if
        256 c-zalloc dup 256 syscall.getcwd 0 > not if dup 0 u8! end g_ir_cwd swap !
    end
    file-abs-path norm-path str-text
    g_ir_cwd @ dup c-strlen
    let pa pn ca cn in
        cn 0 > pn cn > and if pa cn ca cn s= pa cn + u8@ '/' == and else 0 end if
            pa cn + 1 + pa! pn cn - 1 - pn!
        end
        pa pn tx-append
    end
end

#ssa-annot-text [* | place] -> [* | s:ptr]
# The comment --annotate-asm writes for the place (as annotate-here's: the
# path from the working directory when under it, the line, its text), a C
# string; 0 for none (a place the parser hid).
word ssa-annot-text
    crl-on? if crl-key-text ret end
    dup 7 band dup 1 == swap 4 == or if drop 0 ret end
    dup dup 47 shr swap 1 47 shl 1 - band -8 band as File
    let pl ln f in
        f 0 == ln 0 == or if 0 ret end
        # (--profile's: the line's key, see frame-table)
        tx-begin
        # (ct-program-call-lines': the file's number and the line)
        opt-annot @ 4 band if
            "    ;@ " tx-append f files - File.size / 32 shl ln bor tx-int
            opt-annot @ 1 band not if tx-string g_ir_last_loc pl -8 band ! ret end
            '\n' tx-char
        end
        opt-annot @ 2 band if
            "    ;@ " tx-append pl place-key tx-int
            opt-annot @ 2 == if tx-string g_ir_last_loc pl -8 band ! ret end
            '\n' tx-char
        end
        "    ; " tx-append
        f tx-path
        ':' tx-char ln tx-int
        f ln ssa-line-of
        let la lk in
            while lk 0 > if la u8@ dup 32 == swap 9 == or else 0 end do la 1 + la! lk 1 - lk! end
            while lk 0 > if la lk + 1 - u8@ dup 32 == over 9 == or swap 13 == or else 0 end do lk 1 - lk! end
            lk if "  " tx-append la lk tx-append end
        end
        tx-string
        g_ir_last_loc pl -8 band !
    end
end

#ssa-annot-rc [*, kind | place] -> [*]
# --annotate-asm in a plain build: l2s's own code of an op of the kind
# (one that writes code) after the comment of its place, when its line is
# not the last one's.
word ssa-annot-rc
    crl-on? if crl-note-rc ret end
    let k pl in
        k 4 == k 5 == or k 15 == or k 20 == or k 21 == or k 23 == or if ret end
        pl 0 == if ret end
        pl 47 shr pl 1 47 shl 1 - band -8 band
        let ln f in
            f an-file @ == ln an-line @ == and if ret end
            c-world
            pl ssa-annot-text
            dup 0 == if drop ret end
            an-file f ! an-line ln !
            dup dup c-strlen say ca-free
        end
    end
end

#ssa-plain? [*] -> [* | flag:flag]
# -O3's SSA form may write the code: --annotate-asm's build is a plain one
# then, the form writing its notes from the ops' places.
word ssa-plain?
    opt-o3 @ opt-o0 @ opt-noai @ or not and opt-nopass @ 2 band 0 == and
end

# ---- --check-rstack and --check-dstack: each word's checks around its code --

#ssa-chk? [*] -> [* | flag:flag]
# A plain build with the stack checks: -O3's, whose words get them at their
# labels (see ssa-chk-enter), not as the parser reads them.
word ssa-chk? opt-rs @ opt-ds @ or if ssa-plain? else 0 end end

#ssa-rq-calls? [*, entry:Entry | depth:int] -> [* | flag:flag]
# The word calls one whose R: effect is `R: ?` (in the inline words it
# copies too): it is not checked, as the parser's checks leave it.
word ssa-rq-calls?
    let e:Entry dp in
        dp 16 > if 0 ret end
        e rc-rec dup CodeOps.at@ swap CodeOps.count@ 0
        let p n i in
            while i n < do
                p i CodeOp.[]
                let o:CodeOp in
                    o.kind@ 7 == if
                        o rc-res
                        let c:Entry in
                            c if
                                c rq-word? if 1 ret end
                                c.kind@ 2 == if c dp 1 + ssa-rq-calls? if 1 ret end end
                            end
                        end
                    elif o.kind@ 5 == if
                        o.x@
                        let c:Entry in
                            c rq-word? if 1 ret end
                            c dp 1 + ssa-rq-calls? if 1 ret end
                        end
                    end
                end
                i 1 + i!
            end
        end
        0
    end
end

#ssa-chk-say [*, out:any | s:ptr] -> [*]
# A line of the checks: into the output (out 0), the code after the
# program's (-1, see ssa-chk-stubs) or the SSA form's text.
word ssa-chk-say
    let out s in
        out 0 == if s dup c-strlen say
        elif out -1 == if
            s c-strlen
            let n in
                g_chk_n @ n + 1 + g_chk_cap @ > if
                    g_chk_n @ n + 1 + g_chk_cap @ 2 * max 4096 max
                    let c in g_chk_txt g_chk_txt @ c c-xrealloc ! g_chk_cap c ! end
                end
                g_chk_txt @ g_chk_n @ + s n memmove
                g_chk_txt @ g_chk_n @ + n + 10 u8!
                g_chk_n g_chk_n @ n + 1 + !
            end
        else out s c-emit_line end
        s ca-free
    end
end

#ssa-chk-stubs [*] -> [*]
# Where the words' --check-rstack checks return to (see ssa-chk-enter):
# after the program's code (past __l2_text_end, which names no word for
# the crash handler's walk).
word ssa-chk-stubs
    ssa-ready @ not if ret end
    g_chk_n @ 0 == if ret end
    g_chk_txt @ g_chk_n @ put-bytes
    g_chk_n 0 !
end

#ssa-chk-db [*, out:any | entry:Entry] -> [*]
# "db" the name's bytes and 10 (after the call of a failed check's
# routine, which prints them).
word ssa-chk-db
    let out e:Entry in
        tx-begin "    db " tx-append
        e.name@ e.name_len@
        let a n in
            0
            let i in
                while i n < do a i + u8@ tx-int "," tx-append i 1 + i! end
            end
        end
        "10" tx-append tx-string out swap ssa-chk-say
    end
end

#ssa-chk-needs [* | entry:Entry] -> [* | n:int]
# The cells its effect comment says it takes (the parser's fx-needs, read
# from its file).
word ssa-chk-needs
    lw-rec
    let r:Def in
        r.effect@ if r.effect@ Effect.needs@ ret end
        r.at@ 0 == r.file@ 0 == or if 0 ret end
        file @ file r.file@ ! r.at@ fx-needs swap file swap !
    end
end

#ssa-chk-enter [*, entry:Entry | out:FunctionEmitter] -> [*]
# The checks at the word's label (just written): --check-dstack's of the
# cells its effect comment says it takes, then --check-rstack's, which
# calls the code after it (its body) and checks r13 when it returns (its
# R: effect's change made), so every way out of the body is checked; as
# the parser's checks, not of _start, nor with an R: effect not known or a
# call of a word of `R: ?`.  A word with a register body has them there
# (out: its text), not in the code moving its cells (out 0, the output).
word ssa-chk-enter
    let e:Entry out in
        # (the program's code, written from its ops)
        ssa-chk? rc-off @ and not if ret end
        e.name@ e.name_len@ "_start" s= if ret end
        # (a word's: not an :asm word's, an inline word's or a callback's)
        e.kind@ 0 != e.flags@ 0x200000 band 0 != or if ret end
        ssa-ready @ not if ret end
        ssa-dict @ e ssa-name c-dictionary_lookup
        dup if Word.definition@ end
        dup if Definition.l2s_entry@ e == end
        not if ret end
        out 0 == if
            g_ir_reg e ssa-name strmap_get
            dup if IrRegWord.in@ 0 >= end
            if ret end
        end
        opt-ds @ if
            e ssa-chk-needs new-label
            let nd lab in
                tx-begin
                nd 0 > if "    lea rax, [r12 + " tx-append nd 8 * 1 - tx-int "]" tx-append
                else "    lea rax, [r12 - 1]" tx-append end
                tx-string out swap ssa-chk-say
                out "    lea rcx, [rel dstack_top]" drop str_dup ssa-chk-say
                out "    sub rax, rcx" drop str_dup ssa-chk-say
                tx-begin "    cmp rax, " tx-append opt-dsz @ dup 0 == if drop 65536 end tx-int tx-string out swap ssa-chk-say
                tx-begin "    jae L2DK" tx-append lab tx-int tx-string out swap ssa-chk-say
                out "    call __l2_dstack_fail" drop str_dup ssa-chk-say
                out e ssa-chk-db
                tx-begin "L2DK" tx-append lab tx-int ":" tx-append tx-string out swap ssa-chk-say
            end
        end
        opt-rs @ if
            e fx-rdecl
            fx-rok @ fx-rkn @ not and if ret end
            fx-rok @ if fx-rout @ fx-rin @ - else 0 end
            # (after the effect read: the callees' are read then)
            e 0 ssa-rq-calls? if drop ret end
            new-label
            let net lab in
                # (r13 as it is to be at the returns, then where they go:
                # the check, out of the words' code; r11 is free at a call)
                out "    push r13" drop str_dup ssa-chk-say
                net 0 > if tx-begin "    sub qword [rsp], " tx-append net 8 * tx-int tx-string out swap ssa-chk-say end
                net 0 < if tx-begin "    add qword [rsp], " tx-append 0 net - 8 * tx-int tx-string out swap ssa-chk-say end
                tx-begin "    lea r11, [rel L2RC" tx-append lab tx-int "]" tx-append tx-string out swap ssa-chk-say
                out "    push r11" drop str_dup ssa-chk-say
                tx-begin "L2RC" tx-append lab tx-int ":" tx-append tx-string -1 swap ssa-chk-say
                -1 "    cmp r13, [rsp]" drop str_dup ssa-chk-say
                tx-begin "    jne L2RS" tx-append lab tx-int tx-string -1 swap ssa-chk-say
                -1 "    lea rsp, [rsp + 8]" drop str_dup ssa-chk-say
                -1 "    ret" drop str_dup ssa-chk-say
                tx-begin "L2RS" tx-append lab tx-int ":" tx-append tx-string -1 swap ssa-chk-say
                -1 "    call __rstack_fail" drop str_dup ssa-chk-say
                -1 e ssa-chk-db
                rs-used 1 !
            end
        end
    end
end

#ssa-op-word? [*, p:CodeOp, i:int, w:ptr | n:int] -> [* | flag:flag]
# Op i calls the word of the name.
word ssa-op-word?
    let p i w n in p i CodeOp.[] let o:CodeOp in o.kind@ 7 == if o.x@ o.y@ w n s= else 0 end end end
end

#ssa-op-cell? [*, p:CodeOp, i:int | j:int] -> [* | flag:flag]
# Ops i and j are the address of one local's cell.
word ssa-op-cell?
    let p i j in
        p i CodeOp.[] p j CodeOp.[] let a:CodeOp b:CodeOp in
            a.kind@ 17 == b.kind@ 17 == and a.x@ b.x@ == and a.y@ b.y@ == and
        end
    end
end

#ssa-op-field? [*, p:CodeOp, i:int | j:int] -> [* | flag:flag]
# Op i reads a field, S.F@, and op j sets it, S.F!.
word ssa-op-field?
    let p i j in
        p i CodeOp.[] p j CodeOp.[] let a:CodeOp b:CodeOp in
            a.kind@ 7 == b.kind@ 7 == and a.y@ b.y@ == and a.y@ 1 > and not if 0 ret end
            a.x@ b.x@ let g:ptr s:ptr in
                g a.y@ + 1 - u8@ '@' == s b.y@ + 1 - u8@ '!' == and not if 0 ret end
                g a.y@ 1 - s b.y@ 1 - s=
            end
        end
    end
end

#ssa-turned-sum? [*, p:CodeOp, i:int | n:int] -> [* | flag:flag]
# Op i is the + of `V x + x!` or `V p.f@ + p.f!` (what V x+! and V p.f+! are): it
# is written as that of `x V + x!`, as the operand on the left is the one whose
# register the sum gets.
word ssa-turned-sum?
    let p i n in
        i 2 < i 3 + n >= or if 0 ret end
        p i "+" ssa-op-word? not if 0 ret end
        p i 1 - "@" ssa-op-word? if
            p i 2 - i 1 + ssa-op-cell? not if 0 ret end
            p i 2 + "swap" ssa-op-word? not if 0 ret end
            p i 3 + "!" ssa-op-word? ret
        end
        i 3 < i 4 + n >= or if 0 ret end
        p i 1 - i 4 + ssa-op-field? not if 0 ret end
        p i 3 - i 1 + ssa-op-cell? not if 0 ret end
        p i 2 - "@" ssa-op-word? p i 2 + "@" ssa-op-word? and p i 3 + "swap" ssa-op-word? and
    end
end

#ssa-def-make [* | entry:Entry] -> [* | Definition]
# The form's definition of a word of code.
word ssa-def-make
    Definition.size c-zalloc
    let e:Entry d:Definition in
        e ssa-name d.name!
        e d.l2s_entry!
        e.flags@
        let f in
            f 1 band 0 != d.immediate!
            f 4 band 0 != d.compile_only!
            f 512 band 0 != d.preserve_def!
        end
        # (one made a word by ct-def-set-flag is called)
        e rc-flag-inline? d.inline_def!
        e d.fx.addr ssa-fx
        e rc-rec dup CodeOps.at@ swap CodeOps.count@
        let p:CodeOp n in
            # (the definition's label first)
            n 0 == if 1 else p.kind@ 4 != end if
                100 d.l2s_refused!
            end
            # (the default level, -O2: a large word it does not write is only called)
            n 400 > if e hot-only? if 101 d.l2s_refused! d ret end end
            p n ssa-aliases
            ssa-mn 0 ! ssa-mskip 0 ! ssa-mdrop 0 ! ssa-mguard 0 ! ssa-mgcopy 0 !
            # (--coverage: the points made first, pushed before their ops, a
            # label's after it, those of a match's skipped tests and of the
            # copy of its cell once they are past)
            cv-n @ opt-cov @ if e ssa-cov-plan else 0 end cv-n @ 0 0
            # (ct-program-call-lines: an inline word's ops are at its call's)
            opt-annot @ opt-pgo @ or if
                opt-annot @ 7 band 4 == e rc-flag-inline? and if 0 else e rc-dl-slot @ end
            else 0 end 0
            let c0 ct c1 cd i pl pi in 0 with sn in
                while i n < if d.l2s_refused@ not else 0 end do
                    # (--annotate-asm: the ops made for the last op its place)
                    pl if d sn pl pi 8 * + @ ssa-loc-stamp i pi! end
                    ct if
                        # (a clause's label: the points of its tests the
                        # clause's, made where the form tests it)
                        ssa-mskip @ if p i CodeOp.[] CodeOp.kind@ 10 == else 0 end if
                            p i CodeOp.[] CodeOp.x@ 0 ssa-mclause?
                            dup if ClauseNote.first@ as ptr end
                            dup if ct cd i ssa-cov-join dup if ssa-cov-word end MatchClause.cov! i cd! else drop end
                        end
                        ssa-mskip @ ssa-mdrop @ or ssa-mgcopy @ or not if
                            ct cd i d 0 ssa-cov-flush
                            ct i i 1 + d 1 ssa-cov-flush
                            i cd!
                        end
                    end
                    p i CodeOp.[] d ssa-match-op
                    dup 0 < if drop 1 d.l2s_refused! continue end
                    if i 1 + i! continue end
                    p i CodeOp.[] CodeOp.kind@ 0 == if
                        p i n d ssa-text-ops
                        dup 0 < if drop 1 d.l2s_refused! else i! end
                    else
                        p i CodeOp.[] d ssa-op not if
                            # (the kind of the op, plus 1: the reason given)
                            p i CodeOp.[] CodeOp.kind@ 1 + d.l2s_refused!
                        end
                        p i n ssa-turned-sum? if d.body.data@ d.body.len@ 1 - Op.[] 1 Op.lit_kind! end
                        i 1 + i!
                    end
                end
                # (a match left open: not as l2s writes one)
                ssa-mn @ ssa-mskip @ or ssa-mdrop @ or ssa-mguard @ or ssa-mgcopy @ or if
                    d.l2s_refused@ 0 == if 1 d.l2s_refused! end
                end
                pl if d sn pl pi 8 * + @ ssa-loc-stamp end
                ct if
                    ct cd n d 0 ssa-cov-flush
                    # (a definition the form refuses: its points made again
                    # by l2s's own code, these taken back when the last)
                    d.l2s_refused@ if cv-n @ c1 == if cv-n c0 ! end end
                end
            end end
        end
        d
    end
end

#ssa-asm-make [* | entry:Entry] -> [* | AsmDefinition]
word ssa-asm-make
    AsmDefinition.size c-zalloc
    let e:Entry d:AsmDefinition in
        e ssa-name d.name!
        e d.l2s_entry!
        e.asmtext@ dup if 8 + else drop "" drop end d.body!
        e.flags@
        let f in
            f 1 band 0 != d.immediate!
            f 4 band 0 != d.compile_only!
            f 128 band 0 != d.inline_def!
            f 512 band 0 != d.preserve_def!
        end
        e d.fx.addr ssa-fx
        d
    end
end

#ssa-decl-reg [* | reg:int] -> [* | r:int]
# A declared operand's general register (x86's number) as the form numbers
# its registers (ir_regs: rbx rcx rsi rdi r8 r9 r10 r14 rax rdx; -1: one it
# does not allocate, or rbx or r14, which a register body keeps for its
# caller).
word ssa-decl-reg
    dup 0 < over 15 > or if drop -1 ret end
    "819---23456-----" drop + u8@
    dup '-' == if drop -1 else '0' - end
end

#ssa-decl-ra [* | rec:AsmDecl] -> [* | ra:IrAsmRegs]
# A call of an :asm word that declares its operands, as the form's copies of
# :asm bodies are (ir_asm_regs_read's record): its body copied in (mid)
# when it may be, else wr_NAME called; the inputs in their registers, at most
# 6, one or two new values left (0: not so; kept in the record).
word ssa-decl-ra
    dup AsmDecl.ra@ as ptr dup if nip dup -1 == if drop 0 end ret end drop
    let r:AsmDecl in
        -1 r.ra!
        opt-leak @ if 0 ret end
        r.flags@ 16 band if r ir_simd_decl dup if dup as int r.ra! end ret end
        r.flags@
        let f in
            f 8 band not if 0 ret end
            f 4 band not f 2 band not and if 0 ret end
        end
        IrAsmRegs.size c-zalloc
        let ra:IrAsmRegs in
            -1 ra.out_reg!
            0 0
            let k c in
                while k r.nins@ < do
                    k r ad-in
                    let it:OperandIn in
                        it.reg@ 0 >= if
                            c 6 >= if ra c-free 0 ret end
                            it.gen@ ssa-decl-reg
                            dup 0 < if drop ra c-free 0 ret end
                            c swap ra.arg_reg![]
                            c k ra.arg_cell![]
                            c 1 + c!
                        end
                    end
                    k 1 + k!
                end
                c ra.nargs!
                0 k! 0 c!
                while k r.nouts@ < do
                    k r ad-out
                    let it:OperandOut in
                        it.input@ 0 >= if
                            k it.input@ ra.out_from![]
                        else
                            c 2 >= if ra c-free 0 ret end
                            it.gen@ ssa-decl-reg
                            dup 0 < if drop ra c-free 0 ret end
                            c if 1 + ra.out2! else ra.out_reg! end
                            k -1 c - ra.out_from![]
                            c 1 + c!
                        end
                    end
                    k 1 + k!
                end
            end
            # (the body copied, or the call of wr_NAME; what it changes)
            r.flags@ 4 band
            let inl in
                inl if r.mid@ else r.wrl@ end 8 + str_dup
                ra.code!
                r.mid@ 8 + inl not ir_asm_text_clobbers
                let m in
                    m 1023 == m 129 band 0 != or if ra.code@ c-free ra c-free 0 ret end
                    0
                    let i in
                        while i ra.nargs@ < do
                            m 1 i ra.arg_reg@[] shl bor m!
                            i 1 + i!
                        end
                    end
                    ra.out_reg@ 0 >= if m 1 ra.out_reg@ shl bor m! end
                    ra.out2@ if m 1 ra.out2@ 1 - shl bor m! end
                    m ra.clobbers!
                end
            end
            r.flags@ 4 band ra.out2@ 0 == and if r ra ir_fp_decl end
            ra as int r.ra!
            ra
        end
    end
end

#ssa-decl-call [*, b:IrBuilder | word:Word] -> [* | flag:flag]
# The call of an :asm word that declares its operands, made from the
# declaration (ssa-decl-ra; 0: not so).
word ssa-decl-call
    let b w:Word in
        w.asm_def@ dup 0 == if drop 0 ret end
        AsmDefinition.l2s_entry@ dup 0 == if drop 0 ret end
        dup hot-wr
        ad-rec dup 0 == if drop 0 ret end
        dup ssa-decl-ra dup 0 == if 2drop 0 ret end
        let r:AsmDecl ra:IrAsmRegs in
            # (the stdlib's memmove, memcpy and memeq: see ir_copy_len)
            ra.sized@ 0 == ra.nargs@ 3 == and if
                w.asm_def@ AsmDefinition.l2s_entry@
                let e:Entry in
                    e.name@ e.name_len@ "memmove" s= e.name@ e.name_len@ "memcpy" s= or if 0x500
                    elif e.name@ e.name_len@ "memeq" s= if 0x501 else -1 end
                    e lw-rec Def.file@ file-stdlib? not if drop -1 end
                    ra.sized!
                end
            end
            b ra r.nins@ r.nouts@ ra.vec@ if ir_simd_call else ir_rasm end
            1
        end
    end
end

#ssa-starts? [*, addr:ptr, n:int, prefix-addr:ptr | prefix-n:int] -> [* | flag:flag]
word ssa-starts?
    let a n pa pn in
        pn n > if 0 ret end
        a pn pa pn s=
    end
end

#ssa-num [* | s:ptr] -> [*, n:int | flag:flag]
# The decimal number at s, and whether one was there.
word ssa-num
    0 0
    let s v k in
        while s k + u8@ c-isdigit do v 10 * s k + u8@ '0' - + v! k 1 + k! end
        v k 0 >
    end
end

#ssa-with-word [*, name:ptr | word:Word] -> [* | flag:flag]
# The word made for one of the form's with words (__with_enter_N,
# __with_leave, __wl_LEVEL_CELL).
word ssa-with-word
    0 0 0
    let s w:Word a n body in
        s a!
        s c-strlen n!
        a n "__with_leave" s= if
            2 w.with_op!
            "    mov r13, rbp\n    mov rbp, [r13]\n    add r13, 8\n" drop body!
        elif a n "__with_enter_" ssa-starts? if
            a 13 + ssa-num not if drop 0 ret end
            1 w.with_op!
            dup w.with_a!
            tx-begin "    sub r13, 8\n    mov [r13], rbp\n    mov rbp, r13\n    sub r13, " tx-append 8 * tx-int "\n" tx-append
            tx-string body!
        elif a n "__wl_" ssa-starts? if
            a 5 + ssa-num not if drop 0 ret end
            dup w.with_a!
            a 5 +
            while dup u8@ '_' != do 1 + end
            1 + ssa-num not if 2drop 0 ret end
            dup w.with_b!
            3 w.with_op!
            let lv q in
                tx-begin
                lv 0 == if
                    "    lea rax, [rbp - " tx-append
                else
                    "    mov rax, rbp\n" tx-append
                    lv for "    mov rax, [rax]\n" tx-append end
                    "    lea rax, [rax - " tx-append
                end
                q 1 + 8 * tx-int "]\n    sub r12, 8\n    mov [r12], rax\n" tx-append
                tx-string body!
            end
        else
            0 ret
        end
        AsmDefinition.size c-zalloc
        dup s AsmDefinition.name!
        dup body AsmDefinition.body!
        w.asm_def!
        1
    end
end

#ssa-cb-asm [*, entry:Entry | name:ptr] -> [* | AsmDefinition]
# A callback's word (NAME.cb, l2s's code as text): an :asm word pushing
# the address of its C entry ([*] -> [* | fn]), called (its code, the
# entry's label after the stub's ret, not copied: the code's text holds
# the entry, and the call keeps it written).
word ssa-cb-asm
    AsmDefinition.size c-zalloc
    let e s d:AsmDefinition in
        s d.name!
        e d.l2s_entry!
        s dup c-strlen 3 - ct_strndup ssa-word-label-new
        let lab in
            tx-begin "    lea rax, [rel l2cb_" tx-append lab tx-cstr
            "]\n    sub r12, 8\n    mov [r12], rax\n    ret\nl2cb_" tx-append lab tx-cstr ":\n" tx-append
            tx-string d.body!
        end
        d.fx.addr
        let fx:StackEffect in
            1 fx.exact!
            1 fx.has_in!
            1 fx.has_out!
            0 fx.in!
            1 fx.out!
        end
        d
    end
end

#c-dictionary_lookup [*, dict | name:ptr] -> [* | Word]
# The word of that name (one not known: a word the form refuses).
word c-dictionary_lookup
    nip
    ssa-dict @ over strmap_get dup if nip ret end drop
    c-str-of-cstr
    Word.size c-zalloc
    let s w:Word in
        s w.name!
        ssa-dict @ s w strmap_set
        s dup c-strlen find-name
        let e:Entry in
            e 0 == if
                s w ssa-with-word not if 1 w.l2s_refused! end
                w ret
            end
            e w.l2s_entry!
            e.flags@ e.kind@
            let f k in
                f 1 band 0 != w.immediate!
                f 4 band 0 != w.compile_only!
                f 0x40000000 band 0 != w.noinline!
                f 0x1000000000 band 0 != w.returns_twice!
                f 0x800000000 band 0 != w.noreturn!
                f 2048 band 0 != w.runtime_only!
                f 0x200000 band if
                    e s ssa-cb-asm w.asm_def!
                    w ret
                end
                e extern? if
                    e.body@
                    let sig:ExternSig in
                        sig.bare@ if 1 w.l2s_refused! w ret end
                        1 w.is_extern!
                        sig.result@ 0 == if "void" else "long" end drop w.extern_ret_type!
                        sig.count@ w.extern_arg_count!
                        sig.count@ w.extern_inputs!
                        sig.result@ 0 != w.extern_outputs!
                        sig.variadic@ 0 != w.extern_variadic!
                    end
                    w ret
                end
                e dict == s "syscall" drop c-strcmp 0 == and if
                    g_builtin_syscall_def @ w.asm_def!
                    w ret
                end
                k 0 == f 16 band 0 != and if
                    e ssa-asm-make w.asm_def!
                    f 128 band 0 != w.inline_def!
                    w ret
                end
                k 0 == k 2 == or if
                    e ssa-def-make w.definition!
                    e rc-flag-inline? w.inline_def!
                    w ret
                end
                1 w.l2s_refused!
                w
            end
        end
    end
end

inline :asm ssa-labmap [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x1e00] } ;   # the words' labels made (by name)

#c-emit_word_label [*, ctx:EmitContext | name:ptr] -> [* | label:ptr]
# A word's label (w_ and the name mangled as l2s's labels are), one string for each name (the form takes two
# addresses of one word, its labels the same pointer, for one value).
word c-emit_word_label
    nip
    ssa-labmap @ 0 == if 32 c-zalloc dup strmap_init ssa-labmap swap ! end
    ssa-labmap @ over strmap_get
    dup if nip ret end
    drop
    dup ssa-word-label-new
    ssa-labmap @ 2 pick str_dup 2 pick strmap_set
    nip
end

#ssa-word-label-new [* | name:ptr] -> [* | label]
# w_ and the name mangled.
word ssa-word-label-new
    tx-begin "w_" tx-append
    dup c-strlen 0
    let a n i in
        n 0 == if "a" tx-append tx-string ret end
        a u8@ c-isdigit if "_" tx-append end
        while i n < do
            a i + u8@
            dup is_alnum? over '_' == or if
                tx-char
            else
                '_' tx-char dup 4 shr hex_char tx-char 15 band hex_char tx-char
            end
            i 1 + i!
        end
    end
    tx-string
end

#c-emit_string_literal [*, ctx:EmitContext | s:ptr] -> [* | label:ptr]
# A string literal's label (S and its number).
word c-emit_string_literal
    nip
    let s in
        s 16 - @ 0x5353415f4c495431 != if
            ssa-bad 1 ! "S0" drop ret
        end
        s 8 - @
        let k in
            # (one label string for each literal, so that the form takes two
            # addresses of one literal for one value)
            k ssa-scap @ >= if
                k 1 + 2 * 256 max
                let c in
                    ssa-strs @ if ssa-strs @ c 8 * ca-realloc else c 8 * ca-alloc end
                    ssa-strs swap !
                    ssa-strs @ ssa-scap @ 8 * + c ssa-scap @ - 8 * 0 fill-bytes
                    ssa-scap c !
                end
            end
            ssa-strs @ k 8 * + @ dup if ret end
            drop tx-begin "S" tx-append k tx-int tx-string
            dup ssa-strs @ k 8 * + swap !
        end
    end
end

#ssa-lit-of [* | label] -> [* | k:int]
# The string literal the label is of (-1: another label's).
word ssa-lit-of
    let l in
        l 0 == if -1 ret end
        l u8@ 'S' != if -1 ret end
        l 1 + ssa-num not if drop -1 ret end
        let k in
            k ssa-scap @ >= if -1 ret end
            ssa-strs @ k 8 * + @ dup 0 == if drop -1 ret end
            l c-strcmp 0 == if k else -1 end
        end
    end
end

#ir_literal_load [*, b:IrBuilder, v:IrValue | out:ptr] -> [* | flag:flag]
# The value v, a load (17: 8 bytes, 18: 1, 2 or 4), reads bytes of a string
# literal at a constant place in it (its NUL counts): out what is there.
word ir_literal_load
    let b:IrBuilder v:IrValue out in
        v.c@ 0 >= if 0 ret end
        # (not one that extends the sign)
        v.k@ 1 band v.kind@ 17 == v.k@ 0 != and or if 0 ret end
        0
        v
        let at x:IrValue in
            # (the address: a literal's label, or constants added to one)
            5 for
                x.label@ if break end
                x.kind@ 3 == x v == or not if 0 ret end
                x v == if
                    x.a@
                else
                    0
                    with k in
                        b x.b@ k ir_is_const if x.a@
                        elif b x.a@ k ir_is_const if x.b@
                        else 0 ret end
                        at k @ + at!
                    end
                end
                dup 0 < if drop 0 ret end
                b.values.data@ swap IrValue.[] x!
            end
            # (a label's address, or the load's own)
            x v == if x.a@ 0 >= else x.kind@ 21 != end if 0 ret end
            x.label@ ssa-lit-of
            let s in
                s 0 < if 0 ret end
                s strings entry text-of
                let a n in
                    v ir_mem_size
                    let size in
                        at 0 < at size + n 1 + > or if 0 ret end
                        # (from the last byte)
                        0
                        size for
                            8 shl
                            at r@ + 1 - dup n < if a + u8@ else drop 0 end bor
                        end
                        out swap !
                    end
                end
            end
        end
        1
    end
end

#c-emit_line [*, builder:FunctionEmitter | line:ptr] -> [*]
# The line kept in the builder's text (the form reads
# back what it wrote), written out once the definition's code is done.
word c-emit_line
    # (--annotate-asm: a note kept for the code, before it)
    g_ir_pend @ if
        over FunctionEmitter.text@ g_ir_pend @ vec-push g_ir_pend 0 !
    end
    c-str-of-cstr swap FunctionEmitter.text@ swap vec-push
end

#ssa-capture [*, builder:FunctionEmitter | from:int] -> [*]
# The output written since from (by l2s's own code) moved
# into the builder's lines.
word ssa-capture
    let bld:FunctionEmitter from in
        obuf @ from +
        let p in
            while p obuf @ on @ + < do
                p obuf @ on @ + line-end
                let q in
                    bld.text@ p q p - c-str-of vec-push
                    q 1 + p!
                end
            end
        end
        on from !
    end
end

#ssa-flush [* | builder] -> [*]
# Its lines written out.
word ssa-flush
    FunctionEmitter.text@
    let t:StrVec in
        0
        while dup t.len@ < do
            t.data@ over 8 * + @ ssa-say
            1 +
        end
        drop
        0 t.len!
    end
end

#c-emit_extern [*, ctx:EmitContext | name:ptr] -> [*]
# (l2s declares its externs where they are defined).
word c-emit_extern 2drop end

#c-emit_extern_call [*, ctx:EmitContext, builder:FunctionEmitter | word:Word] -> [*]
# The call of a C function, its arguments on the
# data stack (a variadic one's count of extra arguments in the context's
# pending_va, as the literal l2s's call takes back).
word c-emit_extern_call
    let ctx:EmitContext bld w:Word in
        w.l2s_entry@
        dup Entry.body@ ExternSig.variadic@ if
            lit-end on @ ! lit-at on @ ! lit-val ctx.pending_va@ !
        end
        on @ swap put-extern-call
        bld swap ssa-capture
    end
end

#c-emit_asm_inline_from [*, ctx:EmitContext, builder:FunctionEmitter, def:AsmDefinition | skip] -> [*]
# An :asm word's body copied.
word c-emit_asm_inline_from
    let ctx bld d:AsmDefinition skip in
        on @
        d.l2s_entry@
        dup if
            rc-asm-copy
        else
            drop
            d.body@
            begin
                dup u8@ 0 == if drop break end
                dup
                while dup u8@ dup 0 != swap '\n' != and do 1 + end
                let from to in from to from - type nl to end
                dup u8@ if 1 + end
            again
        end
        bld swap ssa-capture
    end
end

word c-ct_word_bare_operator drop 0 end
#c-rt_match_plan_of [*, dict | spec:MatchSpec] -> [* | plan:MatchPlan]
# A match's RtMatchPlan, from the spec ssa-match-spec
# made (its clauses' tests RtMatchTests, a string's or not in the
# spec's line).
word c-rt_match_plan_of
    nip
    let spec:MatchSpec in
        MatchPlan.size c-zalloc spec.len@ dup 1 + MatchTests.size * c-zalloc
        let plan:MatchPlan n cl:MatchTests in
            spec.is_str@ plan.is_str!
            cl plan.clauses!
            n plan.n!
            0
            let c in
                while c n < do
                    cl c MatchTests.[] spec.clauses@ c MatchClause.[]
                    let rc:MatchTests mc:MatchClause in
                        mc.tests@ rc.tests! mc.n@ rc.n!
                        mc.guard@ rc.guard! mc.label@ rc.label!
                        mc.cov@ rc.cov!
                    end
                    c 1 + c!
                end
            end
            plan
        end
    end
end

# ---- The form at work: each definition's code -----------------------------

# ---- Words with loops: the default level and -O2 --------------------------------
#
# Without an -O, and at -O2, the form writes the words the program is likely to spend its
# time in, the stack cache the rest (hot-plan, once the optimizer's passes are
# done).  A word's heat is the most loops around a call of it, over the ways
# from main; the words with a loop, of their own or around their calls, are
# taken until their ops reach the budget: HOT_SHARE percent of the program's,
# HOT_OPS at least (at -O2 HOT_SHARE2 and HOT_OPS2).  Of a word the form copies
# up to HOT_COPY ops into another.  L2_LOOP_WORDS=OPS is a budget to test with (0:
# no word).

global hot-tab          # by entry number: 1 a word the form writes, 2 one another
                        # of them calls (0: none chosen)
global hot-off          # a flags line gives a level

struct HotCall          # a call the program's words make
    field to int            # the entry number of the word called
    field depth int         # in how many loops
end

struct HotWord          # by entry number
    field calls int         # its first HotCall, how many
    field ncalls int
    field heat int          # the loops it is called in
    field loops int         # the most loops around an op of it
    field ops int           # 0: no word the optimizer reads
    field queued int
    field called int        # from how many places
    field branches int      # it jumps or returns before the op read
    field endless int       # it calls itself before any way out
end

struct HotPlan
    field words HotWord*
    field calls HotCall*
    field ncalls int
    field at ptr            # each label's place in its word, plus 1
    field ends ptr          # and the place of the last jump back to it, plus 1
    field queue ptr
    field nqueue int
    field nops int
end

const HOT_MAX 6         # the most loops counted
const HOT_OPS 10000
const HOT_SHARE 4
const HOT_OPS2 20000
const HOT_SHARE2 8
const HOT_COPY 32

#hot-build? [*] -> [* | flag:flag]
# The default level (no -O given) or -O2 of a program's plain build: not with an
# option that checks, traces or measures the words as they are written, nor
# the library's eval.
word hot-build?
    opt-o2 @ not if opt-olev @ hot-off @ or if 0 ret end end
    opt-o3 @ opt-nopass @ or opt-noai @ or opt-debug @ or if 0 ret end
    opt-cov @ opt-prof @ or opt-leak @ or opt-annot @ or opt-rs @ or opt-ds @ or if 0 ret end
    opt-ch @ opt-ov @ or opt-nofx @ or opt-ir @ or opt-cfg @ or if 0 ret end
    rc-from @ text-floor @ or if 0 ret end
    rc-plain?
end

#hot-loops [*, p:HotPlan, o:CodeOp | n] -> [*]
# Where the last jump back to each label of a word's n ops is.
word hot-loops
    let p:HotPlan o:CodeOp n in
        n for i in
            o i CodeOp.[]
            let q:CodeOp in
                q.kind@ 10 == if
                    p.at@ q.x@ 8 * + i 1 + ! p.ends@ q.x@ 8 * + 0 !
                elif q.kind@ 8 == q.kind@ 9 == or if
                    p.at@ q.x@ 8 * + @ if p.ends@ q.x@ 8 * + i 1 + ! end
                end
            end
        end
    end
end

#hot-call [*, p:HotPlan, w:HotWord, to:Entry | depth] -> [*]
# A call the word makes, in depth loops.
word hot-call
    let p:HotPlan w:HotWord to depth in
        to dict - Entry.size / p.words@ over HotWord.[]
        let n t:HotWord in
            p.calls@ p.ncalls@ HotCall.[]
            let h:HotCall in n h.to! depth h.depth! end
            p.ncalls@ 1 + p.ncalls!
            w.ncalls@ 1 + w.ncalls!
            t.called@ 1 + t.called!
            # (one that calls itself is a loop)
            t w == if
                w.loops@ 1 max w.loops!
                w.branches@ not if 1 w.endless! end
            end
        end
    end
end

#hot-scan [*, p:HotPlan | e:Entry] -> [*]
# A word's loops and the calls it makes; a word whose address is taken is as
# one called in one more loop.
word hot-scan
    let p:HotPlan e:Entry in
        p.words@ e dict - Entry.size / HotWord.[] e rc-rec dup CodeOps.at@ swap CodeOps.count@ 0
        let w:HotWord o:CodeOp n d in
            n w.ops! p.ncalls@ w.calls! p.nops@ n + p.nops!
            p o n hot-loops
            n for i in
                o i CodeOp.[]
                let q:CodeOp in
                    q.kind@ dup 8 == over 9 == or over 11 == or swap 14 == or if 1 w.branches! end
                    q.kind@ match
                        [11] => d 1 + d!
                        [12] => d 1 - d!
                        [10] => p.ends@ q.x@ 8 * + @ i 1 + > if d 1 + d! end
                        [8 | 9] =>
                            p.at@ q.x@ 8 * + @ if p.ends@ q.x@ 8 * + @ i 1 + == if d 1 - d! end end
                        [7] => q rc-res dup if p w rot d hot-call else drop end
                        [5] => p w q.x@ d hot-call
                        # (its first op is its own label)
                        [4] => q.x@ e != if p w q.x@ d 1 + hot-call end
                        [_] =>
                    end
                end
                d w.loops@ max w.loops!
            end
        end
    end
end

#hot-queue [*, p:HotPlan | i:int] -> [*]
# Word i's calls are to be followed (again).
word hot-queue
    let p:HotPlan i in
        p.words@ i HotWord.[]
        let w:HotWord in
            w.queued@ w.ops@ 0 == or if ret end
            1 w.queued!
        end
        p.queue@ p.nqueue@ 8 * + i ! p.nqueue@ 1 + p.nqueue!
    end
end

#hot-spread [* | p:HotPlan] -> [*]
# Each word's heat: its caller's and the loops around the call, the most.
word hot-spread
    let p:HotPlan in
        while p.nqueue@ do
            p.nqueue@ 1 - p.nqueue!
            p.words@ p.queue@ p.nqueue@ 8 * + @ HotWord.[]
            let w:HotWord in
                0 w.queued!
                w.ncalls@ for i in
                    p.calls@ w.calls@ i + HotCall.[]
                    let h:HotCall in
                        p.words@ h.to@ HotWord.[]
                        let t:HotWord in
                            w.heat@ h.depth@ + HOT_MAX min
                            dup t.heat@ > if t.heat! p h.to@ hot-queue else drop end
                        end
                    end
                end
            end
        end
    end
end

#hot-rank [*, w:HotWord | i:int] -> [* | key:int]
# The words to take first have the least: those with a loop of their own,
# then those in more loops, then the small ones called from many places; the
# word's number last, so that one program has one order.
word hot-rank
    let w:HotWord i in
        w.loops@ if 0 else 16 end HOT_MAX w.heat@ - w.loops@ - 0 max bor
        20 shl w.ops@ 16 * w.called@ 1 max / 0xfffff min bor
        24 shl i bor
    end
end

#hot-budget [* | nops:int] -> [* | n:int]
# The most ops of the words taken, of a program of nops.
word hot-budget
    "L2_LOOP_WORDS" drop c-getenv dup if nip c-atoi else
        drop opt-o2 @ if HOT_SHARE2 * 100 / HOT_OPS2 max else HOT_SHARE * 100 / HOT_OPS max end
    end
end

#hot-pick [* | p:HotPlan] -> [* | n:int]
# The words taken, into hot-tab, how many.
word hot-pick
    let p:HotPlan in
        0
        nwords @ for i in
            p.words@ i HotWord.[]
            let w:HotWord in
                # (one that only calls itself stays a call, which overflows the
                # stack and is told, not a loop without an end)
                w.ops@ 0 > w.heat@ w.loops@ + 0 > and w.endless@ not and dict i Entry.[] Entry.kind@ 0 == and if
                    dup 8 * p.queue@ + w i hot-rank ! 1 +
                end
            end
        end
        p.nops@ hot-budget 0
        let n room taken in
            p.queue@ n sort
            n for k in
                p.queue@ k 8 * + @ 0xffffff band
                let i in
                    p.words@ i HotWord.[] HotWord.ops@
                    dup room <= if room swap - room! taken 1 + taken! hot-tab @ i + 1 u8! else drop end
                end
            end
            taken
        end
    end
end

#hot-plan [*] -> [*]
# The words for the form chosen, at the default level and -O2.
word hot-plan
    0 hot-tab!
    hot-build? not if ret end
    HotPlan.size zero-pages 0
    let p:HotPlan n in
        nwords @ for i in dict i Entry.[] dup rc-opt? if rc-rec CodeOps.count@ n + n! else drop end end
        nwords @ HotWord.size * zero-pages p.words!
        n 1 + HotCall.size * zero-pages p.calls!
        labels @ 1 + 8 * zero-pages p.at!
        labels @ 1 + 8 * zero-pages p.ends!
        nwords @ 1 + 8 * zero-pages p.queue!
        nwords @ for i in dict i Entry.[] dup rc-opt? if p swap hot-scan p i hot-queue else drop end end
        p hot-spread
        nwords @ zero-pages hot-tab!
        p hot-pick 0 == if 0 hot-tab! ret end
        # (those another one calls: with their arguments in registers)
        nwords @ for i in
            hot-tab @ i + u8@ if
                p.words@ i HotWord.[]
                let w:HotWord in
                    w.ncalls@ for k in
                        hot-tab @ p.calls@ w.calls@ k + HotCall.[] HotCall.to@ + dup u8@ if 2 u8! else drop end
                    end
                end
            end
        end
    end
end

#hot-called? [* | entry:Entry] -> [* | flag:flag]
# One of the words chosen that another of them calls.
word hot-called? dict - Entry.size / hot-tab @ + u8@ 2 == end

global hot-wrs          # the :asm words whose register entries they call,
global hot-nwr          # how many

#hot-wr [* | entry:Entry] -> [*]
# One of them calls the :asm word: its register entry (ad-wr-emit) is to be
# written (hot-wr-end), called by its name from now on.
word hot-wr
    hot-tab @ not if drop ret end
    dup ad-rec
    let e:Entry r:AsmDecl in
        r 0 == if ret end
        r.flags@ 6 band r.ra@ or if ret end
        e r ad-wr? not if ret end
        hot-wrs @ 0 == if nwords @ 8 * zero-pages hot-wrs! end
        hot-wrs @ hot-nwr @ 8 * + e ! hot-nwr @ 1 + hot-nwr!
        # (its name mangled in the output, then taken back)
        on @ ct-tb-n @
        let o s in
            "call wr_" type e.name@ e.name_len@ put-mangled
            obuf @ o + on @ o - tb-append on o !
            s tb-take r.wrl!
        end
        r.flags@ 2 bor r.flags!
    end
end

#hot-wr-end [* | blocks] -> [*]
# After the program's words: the register entries called.
word hot-wr-end
    let blocks in
        hot-nwr @ for i in
            hot-wrs @ i 8 * + @
            let e in
                e on @ crash-rpos!
                blocks e dce-blocked? if e on @ dce-rblock-new e ad-wr-emit dce-block-end else e ad-wr-emit end
            end
        end
        0 hot-nwr!
    end
end

#hot-only? [* | entry:Entry] -> [* | flag:flag]
# The form writes the words chosen alone, and the word is none.
word hot-only? hot-tab @ if dict - Entry.size / hot-tab @ + u8@ not else drop 0 end end

#hot-inside? [* | entry:Entry] -> [* | flag:flag]
# A word of code known to leave its caller's return stack alone (rc-rs-pre).
word hot-inside?
    dup Entry.kind@ 0 == over Entry.flags@ 16 band 0 == and if rc-irec @ 0x3000000000000 band 0x1000000000000 == else drop 0 end
end

#ssa-word? [* | entry:Entry] -> [* | flag:flag]
# The SSA form may write the word's code.
word ssa-word?
    ssa-on? not if drop 0 ret end
    opt-o3 @ if drop 1 ret end
    dict - Entry.size / hot-tab @ + u8@
end

#ssa-on? [*] -> [* | flag:flag]
# The SSA form writes definitions' code: at -O3 of an optimized plain
# build (not -O0, --no-peephole, --no-auto-inline or the debug build)
# each, without an -O and at -O2 those hot-plan chose.
word ssa-on?
    opt-o3 @ not if hot-tab @ 0 != ret end
    opt-o0 @ opt-noai @ or if 0 ret end
    opt-nopass @ 2 band if 0 ret end
    opt-debug @ if 0 ret end
    rc-plain?
end

#ssa-say [* | s:ptr] -> [*]
# A line of the output.
word ssa-say dup c-strlen type nl end

inline :asm c-ready [*] -> [* | p:ptr:rax] { lea rax, [rel l2s_vars + 0x38b0] } ;    # the C world made

#c-world [*] -> [*]
# The translated code's memory: its stack of struct and array locals, its
# globals.
word c-world
    c-ready @ if ret end
    c-ready 1 !
    cstk 8388608 ca-alloc !
    cglob-init
end

#ssa-setup [*] -> [*]
# The C world and the form's structures made, the effects found by the
# stack check given (g_fx_exact), the words called with their arguments in
# registers chosen.
word ssa-setup
    ssa-ready @ if ret end
    ssa-ready 1 !
    c-world
    EmitContext.size c-zalloc ssa-ctx swap !
    StrMap.size c-zalloc ssa-dict swap !
    ssa-dict @ strmap_init
    ssa-ctx @ ssa-dict @ EmitContext.dictionary!
    Parser.size c-zalloc ssa-parser swap !
    ssa-parser @ ssa-dict @ Parser.dictionary!
    FunctionEmitter.size c-zalloc ssa-builder swap !
    ssa-builder @ 24 c-zalloc FunctionEmitter.text!
    emit_inline_ops rc-inline-ops !
    # (nor with ct-program-call-lines: a caller left by a jump is on no stack)
    emit_tail_calls opt-leak @ opt-prof @ 2 band or not !
    emit_no_string_dedup opt-nodedup @ !
    emit_ct_run_main ct-main? !
    g_ir_enabled 1 !
    g_ir_report opt-irrep @ 1 band !
    g_ir_annot opt-annot @ if 1 elif opt-pgo @ if 2 else 0 end !
    # (--check-dstack: a word's cells on the data stack when it is called,
    # for its check)
    g_ir_noreg opt-ds @ !
    # (L2_IR_JT_MIN: the fewest values of a jump table, for measuring)
    g_ir_jt_min "L2_IR_JT_MIN" drop c-getenv dup if c-atoi else drop 5 end !
    g_ir_dump opt-irdump @ !
    stdout 1 !
    # (the built-in syscall: l2s's first word)
    AsmDefinition.size c-zalloc
    dup "syscall" drop AsmDefinition.name!
    dup dict Entry.asmtext@ 8 + AsmDefinition.body!
    g_builtin_syscall_def swap !
    g_fx_exact strmap_init
    0
    let i in
        while i nwords @ < do
            i 128 * dict +
            let e:Entry in
                e.seen@ opt-nofx @ not and if
                    e fx-rec
                    let r:FxRec in
                        r.known@ 0 != r.kind@ 1 == and r.inexact@ 0 == and if
                            Fx.size c-zalloc
                            dup 1 Fx.kind!
                            dup r.net@ Fx.net!
                            dup r.needs@ Fx.needs!
                            g_fx_exact e ssa-name rot strmap_set
                        end
                    end
                end
            end
            i 1 + i!
        end
        # (the definitions written, in their order, as the form's)
        0 i!
        while i nwords @ < do
            i 128 * dict +
            let e:Entry in
                e.seen@ e.label@ 0 >= and e extern? not and if opt-o3 @ if 1 else e hot-called? end if
                    ssa-dict @ e ssa-name c-dictionary_lookup
                    let w:Word in
                        w.l2s_entry@ e == if
                            w.definition@ if
                                Form.size c-zalloc
                                dup 0 Form.kind!
                                dup w.definition@ Form.ptr!
                                ssa-parser @ Parser.module.addr over Form.size vec-push-agg
                                ca-free
                            elif w.asm_def@ if
                                Form.size c-zalloc
                                dup 1 Form.kind!
                                dup w.asm_def@ Form.ptr!
                                ssa-parser @ Parser.module.addr over Form.size vec-push-agg
                                ca-free
                            end
                        end
                    end
                end end
            end
            i 1 + i!
        end
    end
    ssa-ctx @ ssa-parser @ 0 ir_plan_register_words
end

#ssa-reg-stub [*, rw:IrRegWord | lab] -> [*]
# A word with a register body: its cells moved into the
# registers, its body called, its results put back.
word ssa-reg-stub
    let rw:IrRegWord lab in
        0
        let k in
            while k rw.in@ < do
                rw.xmm@ k shr 1 band if
                    tx-begin "    movsd xmm" tx-append k tx-int ", [r12 + " tx-append k 8 * tx-int "]" tx-append tx-string ssa-say
                    k 1 + k! continue
                end
                tx-begin "    mov " tx-append
                k 0 == if "rdi" elif k 1 == if "rsi" elif k 2 == if "rdx" elif k 3 == if "rcx"
                elif k 4 == if "r8" else "r9" end tx-append
                ", [r12 + " tx-append k 8 * tx-int "]" tx-append tx-string ssa-say
                k 1 + k!
            end
            # (its cells popped before the call, as a register call has
            # them: the body's depth is the stack's)
            rw.in@
            dup 0 > if tx-begin "    add r12, " tx-append dup 8 * tx-int tx-string ssa-say end
            drop
            tx-begin "    call wr_" tx-append lab 2 + tx-cstr tx-string ssa-say
            rw.out@
            dup 0 > if tx-begin "    sub r12, " tx-append dup 8 * tx-int tx-string ssa-say end
            drop
            0 k!
            while k rw.out@ < do
                rw.xmm@ k 8 + shr 1 band
                tx-begin dup if "    movsd [r12 + " else "    mov [r12 + " end tx-append rw.out@ 1 - k - 8 * tx-int "], " tx-append
                if "xmm" tx-append k tx-int tx-string ssa-say k 1 + k! continue end
                k 0 == if "rax" elif k 1 == if "rdx" elif k 2 == if "rcx" else "rsi" end tx-append
                tx-string ssa-say
                k 1 + k!
            end
            "    ret" say
        end
    end
end

#ssa-emit [* | entry:Entry] -> [* | flag:flag]
# ssa-form, and with --o3-fallbacks a line of a word the form does not
# take: where it is defined and why.
word ssa-emit
    opt-irrep @ 2 band 0 == if ssa-form ret end
    ssa-setup
    g_ir_why 0 !
    dup ssa-form g_ir_why @
    let e:Entry done why in
        done why or if g_ir_ntried g_ir_ntried @ 1 + ! end
        why if
            g_ir_nleft g_ir_nleft @ 1 + !
            tx-begin
            e def-place drop
            let f ln in f if f tx-path ':' tx-char ln tx-int ": " tx-append end end
            "'" tx-append e.name@ e.name_len@ tx-append "' is compiled as at -O2: " tx-append
            # (l2s's own reasons without their "l2s: ")
            why dup c-strlen
            over 5 "l2s: " s= if 5 - swap 5 + swap end
            tx-append "\n" tx-append 2 tx-write drop
        end
        done
    end
end

#ssa-fallbacks-end [*] -> [*]
# --o3-fallbacks' last line.
word ssa-fallbacks-end
    opt-irrep @ 2 band 0 == if ret end
    tx-begin "[info] -O3: " tx-append
    ssa-on? 0 == if "this build's options compile every word as at -O2" tx-append
    elif c-ready @ 0 == if "no words to compile" tx-append
    elif g_ir_nleft @ 0 == if "none of " tx-append g_ir_ntried @ tx-int " words is compiled as at -O2" tx-append
    else
        g_ir_nleft @ tx-int " of " tx-append g_ir_ntried @ tx-int " words compiled as at -O2" tx-append
    end
    "\n" tx-append 2 tx-write drop
end

#ssa-form [* | entry:Entry] -> [* | flag:flag]
# The definition's code written by the SSA form, and the
# pass over it (0: nothing written, the form does not take it).
word ssa-form
    ssa-setup
    on @ 0 0 0
    let e:Entry o0 w:Word d:Definition rw:IrRegWord in
        e.name@ e.name_len@ "_start" s= if 0 ret end
        ssa-dict @ e ssa-name c-dictionary_lookup w!
        w.definition@ d!
        d 0 == if 0 ret end
        d.l2s_entry@ e != if 0 ret end
        # (an inline word lives in its callers: not written by
        # the form unless preserved, main or its address taken)
        e rc-flag-inline? if
            e.flags@ 0x1000200 band 0 == if e.name@ e.name_len@ "main" s= not if 0 ret end end
        end
        # (one l2s keeps: only its fate told, with --ir-report)
        d.l2s_refused@ if
            opt-irrep @ if
                ssa-ctx @ d ssa-builder @ ir_emit_word drop
                ssa-builder @ ssa-flush on o0 !
            end
            0 ret
        end
        # (its label: the first op)
        e rc-rec CodeOps.at@ rc-emit-op
        ssa-bad 0 !
        g_ir_reg d.name@ strmap_get rw!
        rw if rw.in@ 0 >= else 0 end if
            rw ssa-ctx @ d.name@ c-emit_word_label ssa-reg-stub
            1
        else
            ssa-ctx @ d ssa-builder @ ir_emit_word
            ssa-builder @ ssa-flush
        end
        ssa-bad @ if drop 0 g_ir_why "code it could not write" drop ! end
        not if on o0 ! 0 ret end
        o0 ao-region
        rw if rw.in@ 0 >= else 0 end if
            e on @ crash-rpos!
            e on @ dce-rblock-begin
            on @
            ssa-ctx @ d ssa-builder @ ir_emit_register_body
            ssa-builder @ ssa-flush
            ssa-bad @ if "l2s: a register body the SSA form could not write" l2s-die end
            ao-region
        end
        1
    end
end

#rc-slot [* | entry:Entry] -> [*]
# A definition's code (its ops' or, -O3, the SSA form's) and the
# pass over it.
word rc-slot
    # (the label after it: the last region's, not the SSA form's first)
    ao-next @ ao-next 0 !
    let nx in
        dup ssa-word? if dup ssa-emit if drop ret end end
        ao-next nx !
        on @ swap rc-emit ao-region
    end
end

import l2s_ssa_c.sl
import l2s_ssa_fp.sl
import l2s_ssa_vec.sl
