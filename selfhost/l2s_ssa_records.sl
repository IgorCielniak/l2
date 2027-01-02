# l2s's SSA form (-O3): each definition's ops made into a graph of values
# in SSA form, the passes over it, the allocation of registers and the code
# written from it.  It is written in the shape of C (structures in C's
# memory model, C's library calls); l2s_ssa.sl gives it that world.  This
# file: its records and globals.

import lang/short_circuit.sl

# ---- The form's records ------------------------------------------------------

# The block's second edge or its first.
[*, blk:IrBlock | els:bool] -> [* | edge:IrEdge]
inline word ir_edge_of if IrBlock.else_e.addr else IrBlock.then_e.addr end end

struct IrDomShared          # dominators made for one set of edges, shared while they stay so
    field refs int          # by the cache and each IrDom
    field preds IntVec*
    field rpo ptr
    field idom ptr
    field order IntVec
    field nb int
end

struct IrDomCache
    field shared IrDomShared*
    field shape IntVec      # the blocks, the order, each block's end and targets (ir_dom_shape)
    field probe IntVec
end

struct IrDom                # the predecessors, their reverse postorder, the immediate dominators
    field preds IntVec*     # block -> its predecessors (one block of memory with the arrays
                            # below: none is grown, or freed alone)
    field rpo ptr           # block -> its place in reverse postorder, -1
    field idom ptr          # block -> its immediate dominator (the entry: itself)
    field order IntVec      # the blocks in reverse postorder
    field pnz ptr           # value -> a parameter nonzero from every way in: 1, not known to be: 2,
    field npnz int          # not asked: 0
    field repl ptr          # (ir_known_branches: the values settled selections stand for, -1)
    field nb int            # the blocks there were (those made since are in none of the above)
    field shared IrDomShared*       # preds, rpo, idom and order's data: shared with
end                         # the builder's cache (0: this one's own)

struct IrKey                # what two values that are the same have in common
    field kind i32
    field a i32
    field b i32
    field c i32
    field scale i32
    field nargs i32
    field k int
    field disp int
    field epoch int
    field label ptr
    field args i32 6
end

struct IrRepair             # the reads of a join's parameter rewritten after a way into the join
                            # was made to go past it (see ir_repair_start)
    field b IrBuilder*
    field preds IntVec*     # block -> incoming edges: block * 2 + which
    field join int          # the join and its parameter
    field param int
    field from int          # the way made to go past it, and what it passes for the parameter
    field which int
    field value int
    field memo ptr          # block -> the value at its start, -1
    field lost int          # the entry reached (cannot be)
    field readers ptr       # the blocks to look at for reads (ir_past_readers): one given a new
                            # argument is one
end

struct IrHoistKey
    field kind i32
    field ac i32
    field bc i32
    field c i32
    field scale i32
    field v i32
    field blk i32
    field rpo i32
    field a int
    field b int
    field k int
    field disp int
    field label ptr
end

struct HoistVec
    field data IrHoistKey*
    field len int
    field cap int
end

struct IrLin                # kc * count + k0 + ki * inv + k2 * inv2 + acc: a value in a counted
    field kc int            # loop (inv and inv2 ones made before the loop or not changed in it,
    field k0 int            # acc one of the loop's running sums; -1 for none)
    field inv i32
    field acc i32
    field ki int
    field inv2 i32
    field pad0 i32
    field k2 int
end

struct IrLower              # a word's allocation of registers, and its code being written
    field b IrBuilder*
    field out FunctionEmitter*
    field word int          # this word's number, for labels
    field nvals int
    field loc ptr           # value -> its register, 100 + slot, or -1
    field start ptr
    field end ptr
    field uses ptr
    field bstart ptr
    field bend ptr
    field next ptr          # block -> the block after it in order, -1
    field nslots int
    field ranges IntVec*    # value -> where it lives: [start, end] pairs, in order
    field saved ptr         # value -> its slot + 1 when it lives across a call in a register (0: not)
    field late ptr          # ... stored before the calls (store_before), not when made
    field store_before IntVec*      # call -> the values stored to their slots before it
    field regmode int       # a register body: arguments and results in registers
    field pushed int        # rbx and r14 kept by a register body that uses them (a mask)
    field wrap int          # ... and those kept around each call of a word on the stack
    field fused_load int    # a load the block's fused test reads from memory itself, or -1
    field rmw ptr           # a store of (its cell's load) op x: the op + 1; that load and op: -1
    field lea ptr           # x * (2, 3, 4, 5, 8, 9) + k: the add, the product + 1; the product -1
    field ldop ptr          # an operation reading a load's memory itself: the operation, the load
                            # + 1; the load -1
    field clobber_at IntVec # positions of instructions that take registers ...
    field clobber_mask IntVec       # ... and which (bits of ir_regs)
    field clobber_kind IntVec       # ... and what: 0 an instruction, 1 a call, 2 a register call,
                            # 3 :asm put in place or a syscall (a value living across in one of
                            # them may keep it, read back after)
    field clobber_val IntVec        # ... and the instruction
    field passes IntVec*    # value -> the parameters it is passed to
    field rcall_args IntVec*        # value -> the argument registers register calls take it in
    field ret_reg ptr       # value -> the result register a register body's return gives it in, or -1
    field user ptr          # value -> an operation made in its first operand's register reading it, or -1
    field stubs StrVec      # code of the edges' moves, after the word
    field placed StrVec     # labels of those put in place before their target instead
    field tail_call int     # the call emitted as a jump (the last of its block, before a ret), -1
    field frame_head int    # a block the frame (rbx/r14 kept, slots) is made on the ways into, -1:
                            # at the start
    field is_head ptr       # block -> one of those (the parts they dominate do not meet)
    field nheads int
    field in_frame ptr      # block -> in a part of the body with the frame (the blocks a head dominates)
    field frame_at_head int # ... made at frame_head's start (every way in agrees on what goes in
                            # rbx/r14/slots)
    field flag_line ptr     # the line ir_emit_flag_op wrote last
    field frame_defer ptr   # frame_head's parameter -> moved in there, after the frame (not on
                            # the ways in)
    field cur_blk int       # the block being emitted
    field dom IrDom*        # the blocks' dominators, when asked for (ir_nonneg_here)
    field slot_op ptr       # an operation on a value kept across a call and the call's result: the
                            # value + 1 (read from its slot)
    field div_shift ptr     # a division or remainder by 2^k: 1 of a value 0 or more (a shift or an
                            # and: rax, rdx left alone), 2 of another (rdx left alone)
    field no_reload ptr     # a call: the value kept across it not read back after it + 1 (an
                            # operation reads its slot)
    field res_in_place ptr  # a call's result left in rax for the operation reading it
end

struct IrCount              # what a loop counts by (ir_unroll_test)
    field param int         # the parameter's number
    field next int          # its next value
    field limit int
end

struct IrSwap               # values and those in their place (ir_use_swap)
    field from IntVec*
    field to IntVec*
end

struct IrBuilt              # a word's register body as its last check built it
    field b IrBuilder
    field ops OpVec
end

struct IrKept               # a word's build on the stack that planning made, kept for its
    field b IrBuilder       # emission: the same build while every word whose register effect it
    field ops OpVec         # read (log) has that effect still
    field log StrMap
end

struct IrRsReach            # how far up the return stack a word called on the stack reaches: the
    field reach int         # most cells above r13 at its start it reads, writes or drops (the
    field net int           # largest i32: not known), and the cells it leaves there
end

struct Work                 # ir_rs_reach's: a place to go on from
    field pc int
    field depth int
    field frames IntVec
end

struct WorkVec
    field data Work*
    field len int
    field cap int
end

# (the encoder's)
struct X86Tpl               # a line of NASM's table of instructions
    field name u8 24
    field nops int
    field opd int 5
    field deco int 5
    field iflags int
    field code ptr
    field next X86Tpl*          # the instruction's next template, or -1
end

struct X86Reg
    field name u8 8
    field flags int
    field num int
end

struct X86Opnd
    field type int
    field deco int
    field basereg int       # indexes into the register table, or -1
    field indexreg int
    field scale int
    field offset int
    field symbol ptr        # a label in it (an operand with one is not "simple")
    field eaflags int
    field disp_size int
    field hintbase int
    field hinttype int
end

struct X86Insn
    field mnemonic u8 24
    field nops int
    field op X86Opnd 5
    field prefixes int 7
    field evex_brerop int   # the operand with a broadcast or rounding decorator, or -1
    field evex_rm int       # its rounding: 0 rn, 1 rd, 2 ru, 3 rz, 4 sae
    field addr_size int
    field long_jump int
    field rex int           # the encoding (x86_size's)
    field vexreg int
    field vex_cm int
    field vex_wlp int
    field evex_tuple int
    field evex_p u8 8
end

struct X86Field             # bytes of the code a label or an address fills
    field at int
    field size int
    field rel int
    field rip int
    field op X86Opnd*
end

struct X86Out
    field enc ptr
    field addr int
    field b u8 32
    field n int
    field fld X86Field 6
    field nfld int
    field failed ptr        # why it cannot be encoded (the first reason)
end

struct X86Ea
    field type int
    field sib_present int
    field rip int
    field bytes int         # displacement bytes
    field modrm int
    field sib int
    field rex int
    field disp8 int         # a compressed displacement, or 0
    field size int
end

# ---- The globals --------------------------------------------------------------

var emit_inline_ops
var emit_tail_calls
var emit_ct_run_main
var g_builtin_syscall_def 16
var g_fx_exact 32
var g_ir_labels StrMap      # a global's label -> the one text of it that values have
var g_ir_reg StrMap
var g_ir_reg_log
var g_ir_regmode
var g_ir_reg_in
var g_ir_reg_out
var g_ir_dump
var g_ir_report
var g_ir_reg_why StrMap
var g_ir_reg_fail
var g_ir_spare_values
var g_ir_spare_cap
var g_ir_rs_reach StrMap
var g_ir_rs_reach_init
var g_ir_lz_budget
var g_ir_gvn_mod_div
var g_ir_ctx_dom
var g_ir_ctx_blk
var g_ir_fcls:IrValue
var g_ir_fp_on
var g_ir_fconsts IntVec
var g_ir_reg_xmm
var g_ir_fp_seen
var g_ir_xcalls StrMap
var g_ir_sort_ctx
var g_ir_nn_budget
var g_ir_assumed 64
var g_ir_nassumed
var g_ir_assumed_pos 64
var g_ir_kept StrMap
var g_ir_built StrMap
var g_x86_reg:X86Reg
var g_x86_first StrMap
var g_x86_regs StrMap
var g_x86_loaded
var ir_rs_reach__ret 16
var ir_move_up_ok__stamp
var ir_edge_copy__ret 32

# (the value numbering's hash of its table: each chain's last key, each
# key's one before it and its hash, the mask of the chains)
var g_ir_gvn_heads
var g_ir_gvn_links
var g_ir_gvn_mask

# (L2_IR_OFF, read once: 1 when read, and its value)
var g_ir_off_read
var g_ir_off

# (--annotate-asm: the table of places (l2s's places of the ops values
# are made for) and its room, the number of the one the values being made
# get, the last one written, whether the values' places are kept (1: for
# the notes, 2: for --profile-use); the working
# directory read once; the place of the line text read last: its file,
# line and address; the note to write before the next code; the places
# in the table)
var g_ir_vloc
var g_ir_vloc_cap
var g_ir_cur_loc
var g_ir_last_loc
var g_ir_annot
var g_ir_cwd
var g_ir_lf
var g_ir_ll
var g_ir_lp
var g_ir_pend
var g_ir_nloc

# (no words called with their arguments in registers)
var g_ir_noreg

# (--check-rstack: the code of the words' checks, written after the
# program's: its text, length and room)
var g_chk_txt
var g_chk_n
var g_chk_cap

# (the lowering's blocks not written (ret_only), and the fewest values of
# a chain of tests made a jump table)
var g_ir_ronly
var g_ir_jt_min

# (the moves being written are between a compare and its jump: they keep the flags)
var g_ir_keep_flags
var g_ir_vconsts IntVec

# (the calls of pure words with a loop: 1 kept as calls, 2 those of the
# words in g_ir_pure_won, 0 put in place as any; the words kept, and those
# one of whose calls was merged or hoisted)
var g_ir_pure_keep
var g_ir_pure_kept StrVec
var g_ir_pure_won StrVec

# (--profile-use: the files' lines' keys, the records of the lines with
# samples (a hash table and its size), how many samples, the cold blocks of
# the word being written (a flag each, 0: none))
var g_ir_pk:FileKeys
var g_ir_pgo:LineCount
var g_ir_pgo_cap
var g_ir_pgo_n
var g_ir_cold

# (--o3-fallbacks: why the form did not take the word written last (0: it
# did), how many words were to go through it and how many did not)
var g_ir_why
var g_ir_ntried
var g_ir_nleft

# The label of the blocks a frame is made in, by its address.
[*] -> [* | ptr]
inline word g_ir_frame_label "(frame)" drop end

var ir_stress_forbid__n         # the register --debug's stress leaves out (-2: not read yet)

# ---- Tables the program has as it starts ------------------------------------
#
# Fixed data (lang/fill.sl): a list's number of elements, then its cells.  NAME leaves the
# address of the first one.

const sc_bodies_list [
    "mov rax, [r12]\nsub r12, 8\nmov [r12], rax" drop 0
    "add r12, 8" drop 1
    "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov [r12], rbx\nmov [r12 + 8], rax" drop 2
    "mov rax, [r12 + 8]\nsub r12, 8\nmov [r12], rax" drop 3
    "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov [r12], rcx\nmov [r12 + 8], rax\nmov [r12 + 16], rbx" drop 4
    "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov [r12], rbx\nmov [r12 + 8], rcx\nmov [r12 + 16], rax" drop 5
    "mov rax, [r12]\nadd r12, 8\nmov [r12], rax" drop 6
    "mov rax, [r12]\nmov rbx, [r12 + 8]\nsub r12, 8\nmov [r12], rax\nmov [r12 + 8], rbx\nmov [r12 + 16], rax" drop 7
    "mov rax, [r12]\nmov rbx, [r12 + 8]\nsub r12, 8\nmov [r12], rbx\nsub r12, 8\nmov [r12], rax" drop 8
    "add r12, 16" drop 9
    "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov rdx, [r12 + 24]\nmov [r12], rcx\nmov [r12 + 8], rdx\nmov [r12 + 16], rax\nmov [r12 + 24], rbx" drop 10
    "mov rax, [r12 + 16]\nmov rbx, [r12 + 24]\nsub r12, 8\nmov [r12], rbx\nsub r12, 8\nmov [r12], rax" drop 11
    "mov rax, [r12]\nadd r12, 8\nadd qword [r12], rax" drop 12
    "mov rax, [r12]\nadd r12, 8\nsub qword [r12], rax" drop 13
    "mov rax, [r12]\nadd r12, 8\nimul qword [r12]\nmov [r12], rax" drop 14
    "mov rax, [r12]\nadd r12, 8\nand qword [r12], rax" drop 15
    "mov rax, [r12]\nadd r12, 8\nor qword [r12], rax" drop 16
    "mov rax, [r12]\nadd r12, 8\nxor qword [r12], rax" drop 17
    "mov rcx, [r12]\nadd r12, 8\nshl qword [r12], cl" drop 18
    "mov rcx, [r12]\nadd r12, 8\nsal qword [r12], cl" drop 18
    "mov rcx, [r12]\nadd r12, 8\nshr qword [r12], cl" drop 19
    "mov rcx, [r12]\nadd r12, 8\nsar qword [r12], cl" drop 20
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsete bl\nmov [r12], rbx" drop 21
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetne bl\nmov [r12], rbx" drop 22
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetl bl\nmov [r12], rbx" drop 23
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetg bl\nmov [r12], rbx" drop 24
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetle bl\nmov [r12], rbx" drop 25
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetge bl\nmov [r12], rbx" drop 26
    "mov rax, [r12]\ntest rax, rax\nsetz al\nmovzx rax, al\nmov [r12], rax" drop 27
    "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rax" drop 28
    "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rdx" drop 29
    "mov rax, [r12]\nneg rax\nmov [r12], rax" drop 30
    "not qword [r12]" drop 31
    "inc qword [r12]" drop 32
    "dec qword [r12]" drop 33
    "mov rax, [r12]\nmov rax, [rax]\nmov [r12], rax" drop 34
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\nadd r12, 8\nmov [rbx], rax" drop 35
    "mov rax, [r12]\nmovzx rax, byte [rax]\nmov [r12], rax" drop 36
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\nadd r12, 8\nmov [rbx], al" drop 37
    "mov rax, [r13]\nsub r12, 8\nmov [r12], rax" drop 38
    "mov rax, [r12]\nadd r12, 8\nsub r13, 8\nmov [r13], rax" drop 39
    "mov rax, [r13]\nadd r13, 8\nsub r12, 8\nmov [r12], rax" drop 40
    "add r13, 8" drop 41
    "mov rcx, [r12]\nadd r12, 8\nmov rax, [r12 + rcx * 8]\nsub r12, 8\nmov [r12], rax" drop 42
    "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 16\nadd [rdx], rax" drop 43
    "mov rax, [r12]\nmovzx eax, word [rax]\nmov [r12], rax" drop 44
    "mov rax, [r12]\nmov eax, dword [rax]\nmov [r12], rax" drop 45
    "mov rax, [r12]\nmovsxd rax, dword [rax]\nmov [r12], rax" drop 46
    "mov rax, [r12]\nmovsx rax, word [rax]\nmov [r12], rax" drop 47
    "mov rax, [r12]\nmovsx rax, byte [rax]\nmov [r12], rax" drop 48
    "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 16\nmov [rdx], ax" drop 49
    "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 16\nmov [rdx], eax" drop 50
    "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 8\nmov rax, [rdx + rax * 8]\nmov [r12], rax" drop 51
    "mov rax, [r12]\nmov rcx, [r12 + 8]\nmov rdx, [r12 + 16]\nadd r12, 24\nmov [rdx + rcx * 8], rax" drop 52
]
[*] -> [* | ptr]
inline word sc_bodies sc_bodies_list 8 + end

const fold_bodies_list [
    "mov rax, [r12]\nadd r12, 8\nadd qword [r12], rax" drop 0 2
    "mov rax, [r12]\nadd r12, 8\nsub qword [r12], rax" drop 1 2
    "mov rax, [r12]\nadd r12, 8\nimul qword [r12]\nmov [r12], rax" drop 2 2
    "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rax" drop 3 2
    "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rdx" drop 4 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsete bl\nmov [r12], rbx" drop 5 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetne bl\nmov [r12], rbx" drop 6 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetl bl\nmov [r12], rbx" drop 7 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetg bl\nmov [r12], rbx" drop 8 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetle bl\nmov [r12], rbx" drop 9 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetge bl\nmov [r12], rbx" drop 10 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\nmovzx rcx, cl\nmovzx rdx, dl\nand rcx, rdx\nmov [r12], rcx" drop 11 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\nmovzx rcx, cl\nmovzx rdx, dl\nor rcx, rdx\nmov [r12], rcx" drop 12 2
    "mov rax, [r12]\ntest rax, rax\nsetz al\nmovzx rax, al\nmov [r12], rax" drop 13 1
    "mov rax, [r12]\nneg rax\nmov [r12], rax" drop 14 1
    "mov rax, [r12]\ntest rax, rax\njge .done\nneg rax\n.done:\nmov [r12], rax" drop 15 1
    "mov rax, [r12]\nxor rax, 1\nmov [r12], rax" drop 16 1
    "mov rax, [r12]\nadd r12, 8\nand qword [r12], rax" drop 17 2
    "mov rax, [r12]\nadd r12, 8\nor qword [r12], rax" drop 18 2
    "mov rax, [r12]\nadd r12, 8\nxor qword [r12], rax" drop 19 2
    "not qword [r12]" drop 20 1
    "mov rcx, [r12]\nadd r12, 8\nshl qword [r12], cl" drop 21 2
    "mov rcx, [r12]\nadd r12, 8\nsal qword [r12], cl" drop 21 2
    "mov rcx, [r12]\nadd r12, 8\nshr qword [r12], cl" drop 22 2
    "mov rcx, [r12]\nadd r12, 8\nsar qword [r12], cl" drop 23 2
    "mov rcx, [r12]\nadd r12, 8\nrol qword [r12], cl" drop 24 2
    "mov rcx, [r12]\nadd r12, 8\nror qword [r12], cl" drop 25 2
    "inc qword [r12]" drop 26 1
    "dec qword [r12]" drop 27 1
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovg rbx, rax\nmov [r12], rbx" drop 28 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovl rbx, rax\nmov [r12], rbx" drop 29 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetb bl\nmov [r12], rbx" drop 31 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nseta bl\nmov [r12], rbx" drop 32 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetbe bl\nmov [r12], rbx" drop 33 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetae bl\nmov [r12], rbx" drop 34 2
    "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\nxor edx, edx\ndiv rbx\nmov [r12], rax" drop 35 2
    "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\nxor edx, edx\ndiv rbx\nmov [r12], rdx" drop 36 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmova rbx, rax\nmov [r12], rbx" drop 37 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovb rbx, rax\nmov [r12], rbx" drop 38 2
    "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\ncmp rcx, rbx\ncmovl rcx, rbx\ncmp rcx, rax\ncmovg rcx, rax\nmov [r12 + 16], rcx\nadd r12, 16" drop 30 3
]
[*] -> [* | ptr]
inline word fold_bodies fold_bodies_list 8 + end

const ao_is_gpr64__regs_list [
    "rax" drop "rbx" drop "rcx" drop "rdx" drop "rsi" drop "rdi" drop "rbp" drop "rsp" drop "r8" drop
    "r9" drop "r10" drop "r11" drop "r12" drop "r13" drop "r14" drop "r15" drop
]
[*] -> [* | ptr]
inline word ao_is_gpr64__regs ao_is_gpr64__regs_list 8 + end

const ao_reg_family__fam_list [
    "rax" drop "eax" drop "ax" drop "al" drop "ah" drop
    "rbx" drop "ebx" drop "bx" drop "bl" drop "bh" drop
    "rcx" drop "ecx" drop "cx" drop "cl" drop "ch" drop
    "rdx" drop "edx" drop "dx" drop "dl" drop "dh" drop
    "rsi" drop "esi" drop "si" drop "sil" drop 0
    "rdi" drop "edi" drop "di" drop "dil" drop 0
    "rbp" drop "ebp" drop "bp" drop "bpl" drop 0
    "rsp" drop "esp" drop "sp" drop "spl" drop 0
]
[*] -> [* | ptr]
inline word ao_reg_family__fam ao_reg_family__fam_list 8 + end

const ao_reg_family__high_list [
    "r8" drop "r9" drop "r10" drop "r11" drop "r12" drop "r13" drop "r14" drop "r15" drop
]
[*] -> [* | ptr]
inline word ao_reg_family__high ao_reg_family__high_list 8 + end

const sc_shuffles_list [
    0 1 2 0 0 0 0 0 0
    1 1 0 0 0 0 0 0 0
    2 2 2 1 0 0 0 0 0
    3 2 3 0 1 0 0 0 0
    4 3 3 1 2 0 0 0 0
    5 3 3 2 0 1 0 0 0
    6 2 1 1 0 0 0 0 0
    7 2 3 1 0 1 0 0 0
    8 2 4 0 1 0 1 0 0
    9 2 0 0 0 0 0 0 0
    10 4 4 2 3 0 1 0 0
    11 4 6 0 1 2 3 0 1
]
[*] -> [* | ptr]
inline word sc_shuffles sc_shuffles_list 8 + end

const ir_arg_regs_list [ 3 2 9 1 4 5 ]
[*] -> [* | ptr]
inline word ir_arg_regs ir_arg_regs_list 8 + end

const ir_res_regs_list [ 8 9 1 2 ]
[*] -> [* | ptr]
inline word ir_res_regs ir_res_regs_list 8 + end

const ir_cc_list [
    "e" drop "ne" drop "l" drop "g" drop "le" drop "ge" drop "b" drop "a" drop "be" drop "ae" drop
    "s" drop "ns" drop
]
[*] -> [* | ptr]
inline word ir_cc ir_cc_list 8 + end

const ir_invert_list [ 1 0 5 4 3 2 9 8 7 6 11 10 ]
[*] -> [* | ptr]
inline word ir_invert ir_invert_list 8 + end

const ir_mirror_list [ 0 1 3 2 5 4 7 6 9 8 ]
[*] -> [* | ptr]
inline word ir_mirror ir_mirror_list 8 + end

const ir_kind_names_list [
    "const" drop "entry" drop "param" drop "add" drop "sub" drop "mul" drop "and" drop "or" drop
    "xor" drop "shl" drop "shr" drop "sar" drop "neg" drop "bnot" drop "div" drop "mod" drop "cmp" drop
    "load" drop "loadb" drop "store" drop "storeb" drop "addr" drop "min" drop "max" drop "umin" drop
    "umax" drop "abs" drop "sload" drop "put" drop "rput" drop "call" drop "rload" drop "rpop" drop
    "adj" drop "syscall" drop "sel" drop "rcall" drop "rres" drop "frame" drop
]
[*] -> [* | ptr]
inline word ir_kind_names ir_kind_names_list 8 + end

const ir_known_bodies_list [
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovg rbx, rax\nmov [r12], rbx" drop 1
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovl rbx, rax\nmov [r12], rbx" drop 2
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmova rbx, rax\nmov [r12], rbx" drop 3
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovb rbx, rax\nmov [r12], rbx" drop 4
    "mov rax, [r12]\ntest rax, rax\njge .done\nneg rax\n.done:\nmov [r12], rax" drop 5
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\nmovzx rcx, cl\nmovzx rdx, dl\nand rcx, rdx\nmov [r12], rcx" drop 6
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\nmovzx rcx, cl\nmovzx rdx, dl\nor rcx, rdx\nmov [r12], rcx" drop 7
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetb bl\nmov [r12], rbx" drop 8
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nseta bl\nmov [r12], rbx" drop 9
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetbe bl\nmov [r12], rbx" drop 10
    "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetae bl\nmov [r12], rbx" drop 11
    "mov rcx, [r12]\nadd r12, 8\nmov rax, [r13 + rcx * 8]\nsub r12, 8\nmov [r12], rax" drop 12
    "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov rdx, [r12 + 24]\nsub r12, 8\nmov [r12], rdx\nsub r12, 8\nmov [r12], rcx\nsub r12, 8\nmov [r12], rbx\nsub r12, 8\nmov [r12], rax" drop 13
    "extern sys_argc\nmov rax, [rel sys_argc]\nsub r12, 8\nmov [r12], rax" drop 14
    "mov rax, [r13]\nmov rbx, [r13 + 8]\nmov [r13], rbx\nmov [r13 + 8], rax" drop 15
]
[*] -> [* | ptr]
inline word ir_known_bodies ir_known_bodies_list 8 + end

const ir_cond_set_list [ 2 5 1 4 3 6 1 4 3 6 ]
[*] -> [* | ptr]
inline word ir_cond_set ir_cond_set_list 8 + end

const ir_cond_order_list [ 0 0 1 1 1 1 2 2 2 2 ]
[*] -> [* | ptr]
inline word ir_cond_order ir_cond_order_list 8 + end

const ir_regs_list [
    "rbx" drop "rcx" drop "rsi" drop "rdi" drop "r8" drop "r9" drop "r10" drop "r14" drop "rax" drop
    "rdx" drop "xmm0" drop "xmm1" drop "xmm2" drop "xmm3" drop "xmm4" drop "xmm5" drop "xmm6" drop
    "xmm7" drop "xmm8" drop "xmm9" drop "xmm10" drop "xmm11" drop "xmm12" drop "xmm13" drop "xmm14" drop
    "xmm15" drop
]
[*] -> [* | ptr]
inline word ir_regs ir_regs_list 8 + end

const ir_callable__dynamic_list [ "jmp" drop "call" drop "ret" drop "syscall" drop 0 ]
[*] -> [* | ptr]
inline word ir_callable__dynamic ir_callable__dynamic_list 8 + end

const ir_dynamic_callable__control_list [ "jmp" drop "ret" drop "syscall" drop 0 ]
[*] -> [* | ptr]
inline word ir_dynamic_callable__control ir_dynamic_callable__control_list 8 + end

const ir_word__kinds_list [ 3 4 5 6 7 8 ]
[*] -> [* | ptr]
inline word ir_word__kinds ir_word__kinds_list 8 + end

const ir_build_ops__mmap_args_list [ 0 0 3 34 -1 0 ]
[*] -> [* | ptr]
inline word ir_build_ops__mmap_args ir_build_ops__mmap_args_list 8 + end

const ir_reg_name_bit__regs_list [
    "rbx" drop "ebx" drop "bx" drop "bl" drop "bh" drop 0
    "rcx" drop "ecx" drop "cx" drop "cl" drop "ch" drop 1
    "rsi" drop "esi" drop "si" drop "sil" drop 0 2
    "rdi" drop "edi" drop "di" drop "dil" drop 0 3
    "r8" drop "r8d" drop "r8w" drop "r8b" drop 0 4
    "r9" drop "r9d" drop "r9w" drop "r9b" drop 0 5
    "r10" drop "r10d" drop "r10w" drop "r10b" drop 0 6
    "r14" drop "r14d" drop "r14w" drop "r14b" drop 0 7
    "rax" drop "eax" drop "ax" drop "al" drop "ah" drop 8
    "rdx" drop "edx" drop "dx" drop "dl" drop "dh" drop 9
]
[*] -> [* | ptr]
inline word ir_reg_name_bit__regs ir_reg_name_bit__regs_list 8 + end

const ir_asm_text_clobbers__plain_list [
    "mov" drop "movzx" drop "movsx" drop "movsxd" drop "movabs" drop "lea" drop "add" drop "sub" drop
    "adc" drop "sbb" drop "and" drop "or" drop "xor" drop "not" drop "neg" drop "inc" drop "dec" drop
    "shl" drop "shr" drop "sar" drop "sal" drop "rol" drop "ror" drop "shld" drop "shrd" drop
    "test" drop "cmp" drop "bt" drop "bts" drop "btr" drop "btc" drop "bsf" drop "bsr" drop "lzcnt" drop
    "tzcnt" drop "popcnt" drop "bswap" drop "xchg" drop "xadd" drop "nop" drop "andn" drop "sarx" drop
    "shlx" drop "shrx" drop "rorx" drop "pdep" drop "pext" drop "blsi" drop "blsr" drop "bextr" drop
    "imul" drop 0
]
[*] -> [* | ptr]
inline word ir_asm_text_clobbers__plain ir_asm_text_clobbers__plain_list 8 + end

const ir_asm_text_clobbers__implicit_list [
    "mul" drop 768
    "div" drop 768
    "idiv" drop 768
    "cqo" drop 512
    "cdq" drop 512
    "cwd" drop 512
    "cdqe" drop 256
    "cwde" drop 256
    "cbw" drop 256
    "syscall" drop 258
    "rdtsc" drop 768
    "rdtscp" drop 770
    "cpuid" drop 771
    "cmpxchg" drop 256
    "movsb" drop 14
    "movsq" drop 14
    "stosb" drop 10
    "stosq" drop 10
    "lodsb" drop 262
    "lodsq" drop 262
    "scasb" drop 10
    "scasq" drop 10
    "cmpsb" drop 14
    "cmpsq" drop 14
]
[*] -> [* | ptr]
inline word ir_asm_text_clobbers__implicit ir_asm_text_clobbers__implicit_list 8 + end

const ir_clobbers__argreg_list [ 3 2 9 6 4 5 ]
[*] -> [* | ptr]
inline word ir_clobbers__argreg ir_clobbers__argreg_list 8 + end

const ir_stress_forbid__plain_list [ 0 1 2 3 4 5 6 7 8 9 ]
[*] -> [* | ptr]
inline word ir_stress_forbid__plain ir_stress_forbid__plain_list 8 + end

const ir_stress_forbid__body_list [ 1 2 3 4 5 6 8 9 0 7 ]
[*] -> [* | ptr]
inline word ir_stress_forbid__body ir_stress_forbid__body_list 8 + end

const ir_allocate__body_order_list [ 1 2 3 4 5 6 8 9 0 7 ]
[*] -> [* | ptr]
inline word ir_allocate__body_order ir_allocate__body_order_list 8 + end

const ir_byte_of__names_list [
    "rax" drop "al" drop "rbx" drop "bl" drop "rcx" drop "cl" drop "rdx" drop "dl" drop "rsi" drop
    "sil" drop "rdi" drop "dil" drop "r8" drop "r8b" drop "r9" drop "r9b" drop "r10" drop "r10b" drop
    "r11" drop "r11b" drop "r14" drop "r14b" drop "r15" drop "r15b" drop
]
[*] -> [* | ptr]
inline word ir_byte_of__names ir_byte_of__names_list 8 + end

const ir_emit_binary__ops_list [
    0 0 0 "add" drop "sub" drop "imul" drop "and" drop "or" drop "xor" drop
]
[*] -> [* | ptr]
inline word ir_emit_binary__ops ir_emit_binary__ops_list 8 + end

const ir_flags_hold__logic_list [ "and " drop "or " drop "xor " drop 0 ]
[*] -> [* | ptr]
inline word ir_flags_hold__logic ir_flags_hold__logic_list 8 + end

const ir_flags_hold__arith_list [ "add " drop "sub " drop "neg " drop "inc " drop "dec " drop 0 ]
[*] -> [* | ptr]
inline word ir_flags_hold__arith ir_flags_hold__arith_list 8 + end

const ir_emit_insn__names_list [
    0 0 0 "add" drop "sub" drop "imul" drop "and" drop "or" drop "xor" drop
]
[*] -> [* | ptr]
inline word ir_emit_insn__names ir_emit_insn__names_list 8 + end

const ir_emit_insn__argreg_list [ 3 2 9 6 4 5 ]
[*] -> [* | ptr]
inline word ir_emit_insn__argreg ir_emit_insn__argreg_list 8 + end

const ir_emit_insn__ops_list [ "shl" drop "shr" drop "sar" drop ]
[*] -> [* | ptr]
inline word ir_emit_insn__ops ir_emit_insn__ops_list 8 + end

const ir_emit_insn__moves_list [ "cmovg" drop "cmovl" drop "cmova" drop "cmovb" drop ]
[*] -> [* | ptr]
inline word ir_emit_insn__moves ir_emit_insn__moves_list 8 + end

const ir_emit_insn__ops_2_list [ "add" drop "sub" drop "and" drop "or" drop "xor" drop ]
[*] -> [* | ptr]
inline word ir_emit_insn__ops_2 ir_emit_insn__ops_2_list 8 + end

const ir_lower_word__argreg_list [ 3 2 9 6 4 5 ]
[*] -> [* | ptr]
inline word ir_lower_word__argreg ir_lower_word__argreg_list 8 + end

const x86_size_word__words_list [
    "byte" drop 8
    "word" drop 16
    "dword" drop 32
    "qword" drop 64
    "tword" drop 80
    "oword" drop 128
    "yword" drop 256
    "zword" drop 512
]
[*] -> [* | ptr]
inline word x86_size_word__words x86_size_word__words_list 8 + end

const x86_prefix_word__words_list [
    "lock" drop 2 2
    "rep" drop 1 3
    "repe" drop 1 4
    "repz" drop 1 4
    "repne" drop 1 5
    "repnz" drop 1 5
    "xacquire" drop 1 6
    "xrelease" drop 1 7
    "bnd" drop 1 8
    "nobnd" drop 1 9
    "wait" drop 0 1
    "a16" drop 5 10
    "a32" drop 5 11
    "a64" drop 5 12
    "asp" drop 5 13
    "o16" drop 4 14
    "o32" drop 4 15
    "o64" drop 4 16
    "osp" drop 4 17
    "{rex}" drop 6 18
    "{vex}" drop 6 19
    "{vex2}" drop 6 20
    "{vex3}" drop 6 21
    "{evex}" drop 6 22
    "es" drop 3 23
    "cs" drop 3 24
    "ss" drop 3 25
    "ds" drop 3 26
    "fs" drop 3 27
    "gs" drop 3 28
]
[*] -> [* | ptr]
inline word x86_prefix_word__words x86_prefix_word__words_list 8 + end

const x86_disp8n__fv_n_list [ 16 32 64 4 4 4 16 32 64 8 8 8 ]
[*] -> [* | ptr]
inline word x86_disp8n__fv_n x86_disp8n__fv_n_list 8 + end

const x86_disp8n__hv_n_list [ 8 16 32 4 4 4 ]
[*] -> [* | ptr]
inline word x86_disp8n__hv_n x86_disp8n__hv_n_list 8 + end

const x86_disp8n__dup_n_list [ 8 32 64 ]
[*] -> [* | ptr]
inline word x86_disp8n__dup_n x86_disp8n__dup_n_list 8 + end
