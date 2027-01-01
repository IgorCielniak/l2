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

# ---- The globals (the tables among them set by globals-init) -----------------

var emit_inline_ops
var emit_tail_calls
var emit_ct_run_main
var g_builtin_syscall_def 16
var sc_bodies 864
var sc_shuffles 864
var fold_bodies 960
var g_fx_exact 32
var g_ir_reg StrMap
var g_ir_reg_log
var g_ir_regmode
var g_ir_reg_in
var g_ir_reg_out
var ir_arg_regs 48
var ir_res_regs 32
var g_ir_dump
var g_ir_report
var g_ir_reg_why StrMap
var g_ir_reg_fail
var g_ir_words
var ir_cc 96
var ir_invert 96
var ir_mirror 80
var ir_kind_names 312
var g_ir_spare_values
var g_ir_spare_cap
var ir_known_bodies 240
var g_ir_rs_reach StrMap
var g_ir_rs_reach_init
var g_ir_lz_budget
var g_ir_gvn_mod_div
var ir_cond_set 80
var ir_cond_order 80
var g_ir_ctx_dom
var g_ir_ctx_blk
var g_ir_fill_bytes 136
var g_ir_fill_cells 136
var g_ir_copy_bytes 136
var g_ir_copy_cells 136
var g_ir_frame_label 88
var ir_regs 208
var g_ir_fcls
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
var g_x86_reg
var g_x86_first StrMap
var g_x86_regs StrMap
var g_x86_loaded
var ao_is_gpr64__regs 128
var ao_reg_family__fam 320
var ao_reg_family__high 64
var ir_callable__dynamic 40
var ir_dynamic_callable__control 32
var ir_rs_reach__ret 16
var ir_word__kinds 48
var ir_match_string__code 40
var ir_match_string__cmp 136
var ir_build_ops__mmap_args 48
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
var g_ir_pk
var g_ir_pgo
var g_ir_pgo_cap
var g_ir_pgo_n
var g_ir_cold

# (--o3-fallbacks: why the form did not take the word written last (0: it
# did), how many words were to go through it and how many did not)
var g_ir_why
var g_ir_ntried
var g_ir_nleft
var ir_reg_name_bit__regs 480
var ir_asm_text_clobbers__plain 416
var ir_asm_text_clobbers__implicit 384
var ir_clobbers__argreg 48
var ir_stress_forbid__n
var ir_stress_forbid__plain 80
var ir_stress_forbid__body 80
var ir_allocate__body_order 80
var ir_byte_of__names 192
var ir_emit_binary__ops 72
var ir_flags_hold__logic 32
var ir_flags_hold__arith 48
var ir_emit_insn__names 72
var ir_emit_insn__argreg 48
var ir_emit_insn__ops 24
var ir_emit_insn__moves 32
var ir_emit_insn__ops_2 40
var ir_lower_word__argreg 48
var x86_size_word__words 128
var x86_prefix_word__words 720
var x86_disp8n__fv_n 16
var x86_disp8n__hv_n
var x86_disp8n__dup_n
var ir_qcall_labels

[*] -> [*]
word globals-init
    sc_bodies "mov rax, [r12]\nsub r12, 8\nmov [r12], rax" drop ! sc_bodies 16 + "add r12, 8" drop ! sc_bodies 24 + 1 ! sc_bodies 32 + "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov [r12], rbx\nmov [r12 + 8], rax" drop ! sc_bodies 40 + 2 ! sc_bodies 48 + "mov rax, [r12 + 8]\nsub r12, 8\nmov [r12], rax" drop ! sc_bodies 56 + 3 ! sc_bodies 64 + "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov [r12], rcx\nmov [r12 + 8], rax\nmov [r12 + 16], rbx" drop ! sc_bodies 72 + 4 ! sc_bodies 80 + "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov [r12], rbx\nmov [r12 + 8], rcx\nmov [r12 + 16], rax" drop ! sc_bodies 88 + 5 ! sc_bodies 96 + "mov rax, [r12]\nadd r12, 8\nmov [r12], rax" drop ! sc_bodies 104 + 6 ! sc_bodies 112 + "mov rax, [r12]\nmov rbx, [r12 + 8]\nsub r12, 8\nmov [r12], rax\nmov [r12 + 8], rbx\nmov [r12 + 16], rax" drop ! sc_bodies 120 + 7 ! sc_bodies 128 + "mov rax, [r12]\nmov rbx, [r12 + 8]\nsub r12, 8\nmov [r12], rbx\nsub r12, 8\nmov [r12], rax" drop ! sc_bodies 136 + 8 ! sc_bodies 144 + "add r12, 16" drop ! sc_bodies 152 + 9 ! sc_bodies 160 + "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov rdx, [r12 + 24]\nmov [r12], rcx\nmov [r12 + 8], rdx\nmov [r12 + 16], rax\nmov [r12 + 24], rbx" drop ! sc_bodies 168 + 10 ! sc_bodies 176 + "mov rax, [r12 + 16]\nmov rbx, [r12 + 24]\nsub r12, 8\nmov [r12], rbx\nsub r12, 8\nmov [r12], rax" drop ! sc_bodies 184 + 11 ! sc_bodies 192 + "mov rax, [r12]\nadd r12, 8\nadd qword [r12], rax" drop ! sc_bodies 200 + 12 ! sc_bodies 208 + "mov rax, [r12]\nadd r12, 8\nsub qword [r12], rax" drop ! sc_bodies 216 + 13 ! sc_bodies 224 + "mov rax, [r12]\nadd r12, 8\nimul qword [r12]\nmov [r12], rax" drop ! sc_bodies 232 + 14 ! sc_bodies 240 + "mov rax, [r12]\nadd r12, 8\nand qword [r12], rax" drop ! sc_bodies 248 + 15 ! sc_bodies 256 + "mov rax, [r12]\nadd r12, 8\nor qword [r12], rax" drop ! sc_bodies 264 + 16 ! sc_bodies 272 + "mov rax, [r12]\nadd r12, 8\nxor qword [r12], rax" drop ! sc_bodies 280 + 17 ! sc_bodies 288 + "mov rcx, [r12]\nadd r12, 8\nshl qword [r12], cl" drop ! sc_bodies 296 + 18 ! sc_bodies 304 + "mov rcx, [r12]\nadd r12, 8\nsal qword [r12], cl" drop ! sc_bodies 312 + 18 ! sc_bodies 320 + "mov rcx, [r12]\nadd r12, 8\nshr qword [r12], cl" drop ! sc_bodies 328 + 19 ! sc_bodies 336 + "mov rcx, [r12]\nadd r12, 8\nsar qword [r12], cl" drop ! sc_bodies 344 + 20 ! sc_bodies 352 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsete bl\nmov [r12], rbx" drop ! sc_bodies 360 + 21 ! sc_bodies 368 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetne bl\nmov [r12], rbx" drop ! sc_bodies 376 + 22 ! sc_bodies 384 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetl bl\nmov [r12], rbx" drop ! sc_bodies 392 + 23 ! sc_bodies 400 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetg bl\nmov [r12], rbx" drop ! sc_bodies 408 + 24 ! sc_bodies 416 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetle bl\nmov [r12], rbx" drop ! sc_bodies 424 + 25 ! sc_bodies 432 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetge bl\nmov [r12], rbx" drop ! sc_bodies 440 + 26 ! sc_bodies 448 + "mov rax, [r12]\ntest rax, rax\nsetz al\nmovzx rax, al\nmov [r12], rax" drop ! sc_bodies 456 + 27 ! sc_bodies 464 + "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rax" drop ! sc_bodies 472 + 28 ! sc_bodies 480 + "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rdx" drop ! sc_bodies 488 + 29 ! sc_bodies 496 + "mov rax, [r12]\nneg rax\nmov [r12], rax" drop ! sc_bodies 504 + 30 ! sc_bodies 512 + "not qword [r12]" drop ! sc_bodies 520 + 31 ! sc_bodies 528 + "inc qword [r12]" drop ! sc_bodies 536 + 32 ! sc_bodies 544 + "dec qword [r12]" drop ! sc_bodies 552 + 33 ! sc_bodies 560 + "mov rax, [r12]\nmov rax, [rax]\nmov [r12], rax" drop ! sc_bodies 568 + 34 ! sc_bodies 576 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\nadd r12, 8\nmov [rbx], rax" drop ! sc_bodies 584 + 35 ! sc_bodies 592 + "mov rax, [r12]\nmovzx rax, byte [rax]\nmov [r12], rax" drop ! sc_bodies 600 + 36 ! sc_bodies 608 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\nadd r12, 8\nmov [rbx], al" drop ! sc_bodies 616 + 37 ! sc_bodies 624 + "mov rax, [r13]\nsub r12, 8\nmov [r12], rax" drop ! sc_bodies 632 + 38 ! sc_bodies 640 + "mov rax, [r12]\nadd r12, 8\nsub r13, 8\nmov [r13], rax" drop ! sc_bodies 648 + 39 ! sc_bodies 656 + "mov rax, [r13]\nadd r13, 8\nsub r12, 8\nmov [r12], rax" drop ! sc_bodies 664 + 40 ! sc_bodies 672 + "add r13, 8" drop ! sc_bodies 680 + 41 ! sc_bodies 688 + "mov rcx, [r12]\nadd r12, 8\nmov rax, [r12 + rcx * 8]\nsub r12, 8\nmov [r12], rax" drop ! sc_bodies 696 + 42 ! sc_bodies 704 + "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 16\nadd [rdx], rax" drop ! sc_bodies 712 + 43 ! sc_bodies 720 + "mov rax, [r12]\nmovzx eax, word [rax]\nmov [r12], rax" drop ! sc_bodies 728 + 44 ! sc_bodies 736 + "mov rax, [r12]\nmov eax, dword [rax]\nmov [r12], rax" drop ! sc_bodies 744 + 45 ! sc_bodies 752 + "mov rax, [r12]\nmovsxd rax, dword [rax]\nmov [r12], rax" drop ! sc_bodies 760 + 46 ! sc_bodies 768 + "mov rax, [r12]\nmovsx rax, word [rax]\nmov [r12], rax" drop ! sc_bodies 776 + 47 ! sc_bodies 784 + "mov rax, [r12]\nmovsx rax, byte [rax]\nmov [r12], rax" drop ! sc_bodies 792 + 48 ! sc_bodies 800 + "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 16\nmov [rdx], ax" drop ! sc_bodies 808 + 49 ! sc_bodies 816 + "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 16\nmov [rdx], eax" drop ! sc_bodies 824 + 50 ! sc_bodies 832 + "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 8\nmov rax, [rdx + rax * 8]\nmov [r12], rax" drop ! sc_bodies 840 + 51 ! sc_bodies 848 + "mov rax, [r12]\nmov rcx, [r12 + 8]\nmov rdx, [r12 + 16]\nadd r12, 24\nmov [rdx + rcx * 8], rax" drop ! sc_bodies 856 + 52 !
    sc_shuffles 8 + 1 ! sc_shuffles 16 + 2 ! sc_shuffles 72 + 1 ! sc_shuffles 80 + 1 ! sc_shuffles 144 + 2 ! sc_shuffles 152 + 2 ! sc_shuffles 160 + 2 ! sc_shuffles 168 + 1 ! sc_shuffles 216 + 3 ! sc_shuffles 224 + 2 ! sc_shuffles 232 + 3 ! sc_shuffles 248 + 1 ! sc_shuffles 288 + 4 ! sc_shuffles 296 + 3 ! sc_shuffles 304 + 3 ! sc_shuffles 312 + 1 ! sc_shuffles 320 + 2 ! sc_shuffles 360 + 5 ! sc_shuffles 368 + 3 ! sc_shuffles 376 + 3 ! sc_shuffles 384 + 2 ! sc_shuffles 400 + 1 ! sc_shuffles 432 + 6 ! sc_shuffles 440 + 2 ! sc_shuffles 448 + 1 ! sc_shuffles 456 + 1 ! sc_shuffles 504 + 7 ! sc_shuffles 512 + 2 ! sc_shuffles 520 + 3 ! sc_shuffles 528 + 1 ! sc_shuffles 544 + 1 ! sc_shuffles 576 + 8 ! sc_shuffles 584 + 2 ! sc_shuffles 592 + 4 ! sc_shuffles 608 + 1 ! sc_shuffles 624 + 1 ! sc_shuffles 648 + 9 ! sc_shuffles 656 + 2 ! sc_shuffles 720 + 10 ! sc_shuffles 728 + 4 ! sc_shuffles 736 + 4 ! sc_shuffles 744 + 2 ! sc_shuffles 752 + 3 ! sc_shuffles 768 + 1 ! sc_shuffles 792 + 11 ! sc_shuffles 800 + 4 ! sc_shuffles 808 + 6 ! sc_shuffles 824 + 1 ! sc_shuffles 832 + 2 ! sc_shuffles 840 + 3 ! sc_shuffles 856 + 1 !
    fold_bodies "mov rax, [r12]\nadd r12, 8\nadd qword [r12], rax" drop ! fold_bodies 16 + 2 ! fold_bodies 24 + "mov rax, [r12]\nadd r12, 8\nsub qword [r12], rax" drop ! fold_bodies 32 + 1 ! fold_bodies 40 + 2 ! fold_bodies 48 + "mov rax, [r12]\nadd r12, 8\nimul qword [r12]\nmov [r12], rax" drop ! fold_bodies 56 + 2 ! fold_bodies 64 + 2 ! fold_bodies 72 + "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rax" drop ! fold_bodies 80 + 3 ! fold_bodies 88 + 2 ! fold_bodies 96 + "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rdx" drop ! fold_bodies 104 + 4 ! fold_bodies 112 + 2 ! fold_bodies 120 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsete bl\nmov [r12], rbx" drop ! fold_bodies 128 + 5 ! fold_bodies 136 + 2 ! fold_bodies 144 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetne bl\nmov [r12], rbx" drop ! fold_bodies 152 + 6 ! fold_bodies 160 + 2 ! fold_bodies 168 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetl bl\nmov [r12], rbx" drop ! fold_bodies 176 + 7 ! fold_bodies 184 + 2 ! fold_bodies 192 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetg bl\nmov [r12], rbx" drop ! fold_bodies 200 + 8 ! fold_bodies 208 + 2 ! fold_bodies 216 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetle bl\nmov [r12], rbx" drop ! fold_bodies 224 + 9 ! fold_bodies 232 + 2 ! fold_bodies 240 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetge bl\nmov [r12], rbx" drop ! fold_bodies 248 + 10 ! fold_bodies 256 + 2 ! fold_bodies 264 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\nmovzx rcx, cl\nmovzx rdx, dl\nand rcx, rdx\nmov [r12], rcx" drop ! fold_bodies 272 + 11 ! fold_bodies 280 + 2 ! fold_bodies 288 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\nmovzx rcx, cl\nmovzx rdx, dl\nor rcx, rdx\nmov [r12], rcx" drop ! fold_bodies 296 + 12 ! fold_bodies 304 + 2 ! fold_bodies 312 + "mov rax, [r12]\ntest rax, rax\nsetz al\nmovzx rax, al\nmov [r12], rax" drop ! fold_bodies 320 + 13 ! fold_bodies 328 + 1 ! fold_bodies 336 + "mov rax, [r12]\nneg rax\nmov [r12], rax" drop ! fold_bodies 344 + 14 ! fold_bodies 352 + 1 ! fold_bodies 360 + "mov rax, [r12]\ntest rax, rax\njge .done\nneg rax\n.done:\nmov [r12], rax" drop ! fold_bodies 368 + 15 ! fold_bodies 376 + 1 ! fold_bodies 384 + "mov rax, [r12]\nxor rax, 1\nmov [r12], rax" drop ! fold_bodies 392 + 16 ! fold_bodies 400 + 1 ! fold_bodies 408 + "mov rax, [r12]\nadd r12, 8\nand qword [r12], rax" drop ! fold_bodies 416 + 17 ! fold_bodies 424 + 2 ! fold_bodies 432 + "mov rax, [r12]\nadd r12, 8\nor qword [r12], rax" drop ! fold_bodies 440 + 18 ! fold_bodies 448 + 2 ! fold_bodies 456 + "mov rax, [r12]\nadd r12, 8\nxor qword [r12], rax" drop ! fold_bodies 464 + 19 ! fold_bodies 472 + 2 ! fold_bodies 480 + "not qword [r12]" drop ! fold_bodies 488 + 20 ! fold_bodies 496 + 1 ! fold_bodies 504 + "mov rcx, [r12]\nadd r12, 8\nshl qword [r12], cl" drop ! fold_bodies 512 + 21 ! fold_bodies 520 + 2 ! fold_bodies 528 + "mov rcx, [r12]\nadd r12, 8\nsal qword [r12], cl" drop ! fold_bodies 536 + 21 ! fold_bodies 544 + 2 ! fold_bodies 552 + "mov rcx, [r12]\nadd r12, 8\nshr qword [r12], cl" drop ! fold_bodies 560 + 22 ! fold_bodies 568 + 2 ! fold_bodies 576 + "mov rcx, [r12]\nadd r12, 8\nsar qword [r12], cl" drop ! fold_bodies 584 + 23 ! fold_bodies 592 + 2 ! fold_bodies 600 + "mov rcx, [r12]\nadd r12, 8\nrol qword [r12], cl" drop ! fold_bodies 608 + 24 ! fold_bodies 616 + 2 ! fold_bodies 624 + "mov rcx, [r12]\nadd r12, 8\nror qword [r12], cl" drop ! fold_bodies 632 + 25 ! fold_bodies 640 + 2 ! fold_bodies 648 + "inc qword [r12]" drop ! fold_bodies 656 + 26 ! fold_bodies 664 + 1 ! fold_bodies 672 + "dec qword [r12]" drop ! fold_bodies 680 + 27 ! fold_bodies 688 + 1 ! fold_bodies 696 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovg rbx, rax\nmov [r12], rbx" drop ! fold_bodies 704 + 28 ! fold_bodies 712 + 2 ! fold_bodies 720 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovl rbx, rax\nmov [r12], rbx" drop ! fold_bodies 728 + 29 ! fold_bodies 736 + 2 ! fold_bodies 744 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetb bl\nmov [r12], rbx" drop ! fold_bodies 752 + 31 ! fold_bodies 760 + 2 ! fold_bodies 768 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nseta bl\nmov [r12], rbx" drop ! fold_bodies 776 + 32 ! fold_bodies 784 + 2 ! fold_bodies 792 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetbe bl\nmov [r12], rbx" drop ! fold_bodies 800 + 33 ! fold_bodies 808 + 2 ! fold_bodies 816 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetae bl\nmov [r12], rbx" drop ! fold_bodies 824 + 34 ! fold_bodies 832 + 2 ! fold_bodies 840 + "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\nxor edx, edx\ndiv rbx\nmov [r12], rax" drop ! fold_bodies 848 + 35 ! fold_bodies 856 + 2 ! fold_bodies 864 + "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\nxor edx, edx\ndiv rbx\nmov [r12], rdx" drop ! fold_bodies 872 + 36 ! fold_bodies 880 + 2 ! fold_bodies 888 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmova rbx, rax\nmov [r12], rbx" drop ! fold_bodies 896 + 37 ! fold_bodies 904 + 2 ! fold_bodies 912 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovb rbx, rax\nmov [r12], rbx" drop ! fold_bodies 920 + 38 ! fold_bodies 928 + 2 ! fold_bodies 936 + "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\ncmp rcx, rbx\ncmovl rcx, rbx\ncmp rcx, rax\ncmovg rcx, rax\nmov [r12 + 16], rcx\nadd r12, 16" drop ! fold_bodies 944 + 30 ! fold_bodies 952 + 3 !
    ir_arg_regs 3 ! ir_arg_regs 8 + 2 ! ir_arg_regs 16 + 9 ! ir_arg_regs 24 + 1 ! ir_arg_regs 32 + 4 ! ir_arg_regs 40 + 5 !
    ir_res_regs 8 ! ir_res_regs 8 + 9 ! ir_res_regs 16 + 1 ! ir_res_regs 24 + 2 !
    ir_cc "e" drop ! ir_cc 8 + "ne" drop ! ir_cc 16 + "l" drop ! ir_cc 24 + "g" drop ! ir_cc 32 + "le" drop ! ir_cc 40 + "ge" drop ! ir_cc 48 + "b" drop ! ir_cc 56 + "a" drop ! ir_cc 64 + "be" drop ! ir_cc 72 + "ae" drop ! ir_cc 80 + "s" drop ! ir_cc 88 + "ns" drop !
    ir_invert 1 ! ir_invert 16 + 5 ! ir_invert 24 + 4 ! ir_invert 32 + 3 ! ir_invert 40 + 2 ! ir_invert 48 + 9 ! ir_invert 56 + 8 ! ir_invert 64 + 7 ! ir_invert 72 + 6 ! ir_invert 80 + 11 ! ir_invert 88 + 10 !
    ir_mirror 8 + 1 ! ir_mirror 16 + 3 ! ir_mirror 24 + 2 ! ir_mirror 32 + 5 ! ir_mirror 40 + 4 ! ir_mirror 48 + 7 ! ir_mirror 56 + 6 ! ir_mirror 64 + 9 ! ir_mirror 72 + 8 !
    ir_kind_names "const" drop ! ir_kind_names 8 + "entry" drop ! ir_kind_names 16 + "param" drop ! ir_kind_names 24 + "add" drop ! ir_kind_names 32 + "sub" drop ! ir_kind_names 40 + "mul" drop ! ir_kind_names 48 + "and" drop ! ir_kind_names 56 + "or" drop ! ir_kind_names 64 + "xor" drop ! ir_kind_names 72 + "shl" drop ! ir_kind_names 80 + "shr" drop ! ir_kind_names 88 + "sar" drop ! ir_kind_names 96 + "neg" drop ! ir_kind_names 104 + "bnot" drop ! ir_kind_names 112 + "div" drop ! ir_kind_names 120 + "mod" drop ! ir_kind_names 128 + "cmp" drop ! ir_kind_names 136 + "load" drop ! ir_kind_names 144 + "loadb" drop ! ir_kind_names 152 + "store" drop ! ir_kind_names 160 + "storeb" drop ! ir_kind_names 168 + "addr" drop ! ir_kind_names 176 + "min" drop ! ir_kind_names 184 + "max" drop ! ir_kind_names 192 + "umin" drop ! ir_kind_names 200 + "umax" drop ! ir_kind_names 208 + "abs" drop ! ir_kind_names 216 + "sload" drop ! ir_kind_names 224 + "put" drop ! ir_kind_names 232 + "rput" drop ! ir_kind_names 240 + "call" drop ! ir_kind_names 248 + "rload" drop ! ir_kind_names 256 + "rpop" drop ! ir_kind_names 264 + "adj" drop ! ir_kind_names 272 + "syscall" drop ! ir_kind_names 280 + "sel" drop ! ir_kind_names 288 + "rcall" drop ! ir_kind_names 296 + "rres" drop ! ir_kind_names 304 + "frame" drop !
    ir_known_bodies "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovg rbx, rax\nmov [r12], rbx" drop ! ir_known_bodies 8 + 1 ! ir_known_bodies 16 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovl rbx, rax\nmov [r12], rbx" drop ! ir_known_bodies 24 + 2 ! ir_known_bodies 32 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmova rbx, rax\nmov [r12], rbx" drop ! ir_known_bodies 40 + 3 ! ir_known_bodies 48 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovb rbx, rax\nmov [r12], rbx" drop ! ir_known_bodies 56 + 4 ! ir_known_bodies 64 + "mov rax, [r12]\ntest rax, rax\njge .done\nneg rax\n.done:\nmov [r12], rax" drop ! ir_known_bodies 72 + 5 ! ir_known_bodies 80 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\nmovzx rcx, cl\nmovzx rdx, dl\nand rcx, rdx\nmov [r12], rcx" drop ! ir_known_bodies 88 + 6 ! ir_known_bodies 96 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\nmovzx rcx, cl\nmovzx rdx, dl\nor rcx, rdx\nmov [r12], rcx" drop ! ir_known_bodies 104 + 7 ! ir_known_bodies 112 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetb bl\nmov [r12], rbx" drop ! ir_known_bodies 120 + 8 ! ir_known_bodies 128 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nseta bl\nmov [r12], rbx" drop ! ir_known_bodies 136 + 9 ! ir_known_bodies 144 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetbe bl\nmov [r12], rbx" drop ! ir_known_bodies 152 + 10 ! ir_known_bodies 160 + "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetae bl\nmov [r12], rbx" drop ! ir_known_bodies 168 + 11 ! ir_known_bodies 176 + "mov rcx, [r12]\nadd r12, 8\nmov rax, [r13 + rcx * 8]\nsub r12, 8\nmov [r12], rax" drop ! ir_known_bodies 184 + 12 ! ir_known_bodies 192 + "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov rdx, [r12 + 24]\nsub r12, 8\nmov [r12], rdx\nsub r12, 8\nmov [r12], rcx\nsub r12, 8\nmov [r12], rbx\nsub r12, 8\nmov [r12], rax" drop ! ir_known_bodies 200 + 13 ! ir_known_bodies 208 + "extern sys_argc\nmov rax, [rel sys_argc]\nsub r12, 8\nmov [r12], rax" drop ! ir_known_bodies 216 + 14 ! ir_known_bodies 224 + "mov rax, [r13]\nmov rbx, [r13 + 8]\nmov [r13], rbx\nmov [r13 + 8], rax" drop ! ir_known_bodies 232 + 15 !
    ir_cond_set 2 ! ir_cond_set 8 + 5 ! ir_cond_set 16 + 1 ! ir_cond_set 24 + 4 ! ir_cond_set 32 + 3 ! ir_cond_set 40 + 6 ! ir_cond_set 48 + 1 ! ir_cond_set 56 + 4 ! ir_cond_set 64 + 3 ! ir_cond_set 72 + 6 !
    ir_cond_order 16 + 1 ! ir_cond_order 24 + 1 ! ir_cond_order 32 + 1 ! ir_cond_order 40 + 1 ! ir_cond_order 48 + 2 ! ir_cond_order 56 + 2 ! ir_cond_order 64 + 2 ! ir_cond_order 72 + 2 !
    g_ir_fill_bytes 3 ci32! g_ir_fill_bytes 8 + 1 ci32! g_ir_fill_bytes 12 + 2 ci32! g_ir_fill_bytes 28 + 3 ci32! g_ir_fill_bytes 32 + 1 ci32! g_ir_fill_bytes 36 + 8 ci32! g_ir_fill_bytes 116 + -1 ci32! g_ir_fill_bytes 120 + "rep stosb" drop ! g_ir_fill_bytes 128 + 266 ci32!
    g_ir_fill_cells 3 ci32! g_ir_fill_cells 8 + 1 ci32! g_ir_fill_cells 12 + 2 ci32! g_ir_fill_cells 28 + 3 ci32! g_ir_fill_cells 32 + 1 ci32! g_ir_fill_cells 36 + 8 ci32! g_ir_fill_cells 116 + -1 ci32! g_ir_fill_cells 120 + "rep stosq" drop ! g_ir_fill_cells 128 + 266 ci32!
    g_ir_copy_bytes 3 ci32! g_ir_copy_bytes 8 + 1 ci32! g_ir_copy_bytes 12 + 2 ci32! g_ir_copy_bytes 28 + 2 ci32! g_ir_copy_bytes 32 + 3 ci32! g_ir_copy_bytes 36 + 1 ci32! g_ir_copy_bytes 116 + -1 ci32! g_ir_copy_bytes 120 + "rep movsb" drop ! g_ir_copy_bytes 128 + 14 ci32!
    g_ir_copy_cells 3 ci32! g_ir_copy_cells 8 + 1 ci32! g_ir_copy_cells 12 + 2 ci32! g_ir_copy_cells 28 + 2 ci32! g_ir_copy_cells 32 + 3 ci32! g_ir_copy_cells 36 + 1 ci32! g_ir_copy_cells 116 + -1 ci32! g_ir_copy_cells 120 + "rep movsq" drop ! g_ir_copy_cells 128 + 14 ci32!
    g_ir_frame_label "(frame)" drop 8 memmove
    ir_regs "rbx" drop ! ir_regs 8 + "rcx" drop ! ir_regs 16 + "rsi" drop ! ir_regs 24 + "rdi" drop ! ir_regs 32 + "r8" drop ! ir_regs 40 + "r9" drop ! ir_regs 48 + "r10" drop ! ir_regs 56 + "r14" drop ! ir_regs 64 + "rax" drop ! ir_regs 72 + "rdx" drop !
    ir_regs 80 + "xmm0" drop ! ir_regs 88 + "xmm1" drop ! ir_regs 96 + "xmm2" drop ! ir_regs 104 + "xmm3" drop ! ir_regs 112 + "xmm4" drop ! ir_regs 120 + "xmm5" drop ! ir_regs 128 + "xmm6" drop ! ir_regs 136 + "xmm7" drop ! ir_regs 144 + "xmm8" drop ! ir_regs 152 + "xmm9" drop ! ir_regs 160 + "xmm10" drop ! ir_regs 168 + "xmm11" drop ! ir_regs 176 + "xmm12" drop ! ir_regs 184 + "xmm13" drop ! ir_regs 192 + "xmm14" drop ! ir_regs 200 + "xmm15" drop !
    ao_is_gpr64__regs "rax" drop ! ao_is_gpr64__regs 8 + "rbx" drop ! ao_is_gpr64__regs 16 + "rcx" drop ! ao_is_gpr64__regs 24 + "rdx" drop ! ao_is_gpr64__regs 32 + "rsi" drop ! ao_is_gpr64__regs 40 + "rdi" drop ! ao_is_gpr64__regs 48 + "rbp" drop ! ao_is_gpr64__regs 56 + "rsp" drop ! ao_is_gpr64__regs 64 + "r8" drop ! ao_is_gpr64__regs 72 + "r9" drop ! ao_is_gpr64__regs 80 + "r10" drop ! ao_is_gpr64__regs 88 + "r11" drop ! ao_is_gpr64__regs 96 + "r12" drop ! ao_is_gpr64__regs 104 + "r13" drop ! ao_is_gpr64__regs 112 + "r14" drop ! ao_is_gpr64__regs 120 + "r15" drop !
    ao_reg_family__fam "rax" drop ! ao_reg_family__fam 8 + "eax" drop ! ao_reg_family__fam 16 + "ax" drop ! ao_reg_family__fam 24 + "al" drop ! ao_reg_family__fam 32 + "ah" drop ! ao_reg_family__fam 40 + "rbx" drop ! ao_reg_family__fam 48 + "ebx" drop ! ao_reg_family__fam 56 + "bx" drop ! ao_reg_family__fam 64 + "bl" drop ! ao_reg_family__fam 72 + "bh" drop ! ao_reg_family__fam 80 + "rcx" drop ! ao_reg_family__fam 88 + "ecx" drop ! ao_reg_family__fam 96 + "cx" drop ! ao_reg_family__fam 104 + "cl" drop ! ao_reg_family__fam 112 + "ch" drop ! ao_reg_family__fam 120 + "rdx" drop ! ao_reg_family__fam 128 + "edx" drop ! ao_reg_family__fam 136 + "dx" drop ! ao_reg_family__fam 144 + "dl" drop ! ao_reg_family__fam 152 + "dh" drop ! ao_reg_family__fam 160 + "rsi" drop ! ao_reg_family__fam 168 + "esi" drop ! ao_reg_family__fam 176 + "si" drop ! ao_reg_family__fam 184 + "sil" drop ! ao_reg_family__fam 200 + "rdi" drop ! ao_reg_family__fam 208 + "edi" drop ! ao_reg_family__fam 216 + "di" drop ! ao_reg_family__fam 224 + "dil" drop ! ao_reg_family__fam 240 + "rbp" drop ! ao_reg_family__fam 248 + "ebp" drop ! ao_reg_family__fam 256 + "bp" drop ! ao_reg_family__fam 264 + "bpl" drop ! ao_reg_family__fam 280 + "rsp" drop ! ao_reg_family__fam 288 + "esp" drop ! ao_reg_family__fam 296 + "sp" drop ! ao_reg_family__fam 304 + "spl" drop !
    ao_reg_family__high "r8" drop ! ao_reg_family__high 8 + "r9" drop ! ao_reg_family__high 16 + "r10" drop ! ao_reg_family__high 24 + "r11" drop ! ao_reg_family__high 32 + "r12" drop ! ao_reg_family__high 40 + "r13" drop ! ao_reg_family__high 48 + "r14" drop ! ao_reg_family__high 56 + "r15" drop !
    ir_callable__dynamic "jmp" drop ! ir_callable__dynamic 8 + "call" drop ! ir_callable__dynamic 16 + "ret" drop ! ir_callable__dynamic 24 + "syscall" drop !
    ir_dynamic_callable__control "jmp" drop ! ir_dynamic_callable__control 8 + "ret" drop ! ir_dynamic_callable__control 16 + "syscall" drop !
    ir_word__kinds 3 ! ir_word__kinds 8 + 4 ! ir_word__kinds 16 + 5 ! ir_word__kinds 24 + 6 ! ir_word__kinds 32 + 7 ! ir_word__kinds 40 + 8 !
    ir_match_string__code "repe cmpsb\nsete al\nmovzx eax, al" drop 33 memmove
    ir_match_string__cmp 3 ci32! ir_match_string__cmp 8 + 1 ci32! ir_match_string__cmp 12 + 2 ci32! ir_match_string__cmp 28 + 2 ci32! ir_match_string__cmp 32 + 3 ci32! ir_match_string__cmp 36 + 1 ci32! ir_match_string__cmp 52 + -1 ci32! ir_match_string__cmp 116 + 8 ci32! ir_match_string__cmp 120 + ir_match_string__code ! ir_match_string__cmp 128 + 270 ci32!
    ir_build_ops__mmap_args 16 + 3 ! ir_build_ops__mmap_args 24 + 34 ! ir_build_ops__mmap_args 32 + -1 !
    ir_reg_name_bit__regs "rbx" drop ! ir_reg_name_bit__regs 8 + "ebx" drop ! ir_reg_name_bit__regs 16 + "bx" drop ! ir_reg_name_bit__regs 24 + "bl" drop ! ir_reg_name_bit__regs 32 + "bh" drop ! ir_reg_name_bit__regs 48 + "rcx" drop ! ir_reg_name_bit__regs 56 + "ecx" drop ! ir_reg_name_bit__regs 64 + "cx" drop ! ir_reg_name_bit__regs 72 + "cl" drop ! ir_reg_name_bit__regs 80 + "ch" drop ! ir_reg_name_bit__regs 88 + 1 ! ir_reg_name_bit__regs 96 + "rsi" drop ! ir_reg_name_bit__regs 104 + "esi" drop ! ir_reg_name_bit__regs 112 + "si" drop ! ir_reg_name_bit__regs 120 + "sil" drop ! ir_reg_name_bit__regs 136 + 2 ! ir_reg_name_bit__regs 144 + "rdi" drop ! ir_reg_name_bit__regs 152 + "edi" drop ! ir_reg_name_bit__regs 160 + "di" drop ! ir_reg_name_bit__regs 168 + "dil" drop ! ir_reg_name_bit__regs 184 + 3 ! ir_reg_name_bit__regs 192 + "r8" drop ! ir_reg_name_bit__regs 200 + "r8d" drop ! ir_reg_name_bit__regs 208 + "r8w" drop ! ir_reg_name_bit__regs 216 + "r8b" drop ! ir_reg_name_bit__regs 232 + 4 ! ir_reg_name_bit__regs 240 + "r9" drop ! ir_reg_name_bit__regs 248 + "r9d" drop ! ir_reg_name_bit__regs 256 + "r9w" drop ! ir_reg_name_bit__regs 264 + "r9b" drop ! ir_reg_name_bit__regs 280 + 5 ! ir_reg_name_bit__regs 288 + "r10" drop ! ir_reg_name_bit__regs 296 + "r10d" drop ! ir_reg_name_bit__regs 304 + "r10w" drop ! ir_reg_name_bit__regs 312 + "r10b" drop ! ir_reg_name_bit__regs 328 + 6 ! ir_reg_name_bit__regs 336 + "r14" drop ! ir_reg_name_bit__regs 344 + "r14d" drop ! ir_reg_name_bit__regs 352 + "r14w" drop ! ir_reg_name_bit__regs 360 + "r14b" drop ! ir_reg_name_bit__regs 376 + 7 ! ir_reg_name_bit__regs 384 + "rax" drop ! ir_reg_name_bit__regs 392 + "eax" drop ! ir_reg_name_bit__regs 400 + "ax" drop ! ir_reg_name_bit__regs 408 + "al" drop ! ir_reg_name_bit__regs 416 + "ah" drop ! ir_reg_name_bit__regs 424 + 8 ! ir_reg_name_bit__regs 432 + "rdx" drop ! ir_reg_name_bit__regs 440 + "edx" drop ! ir_reg_name_bit__regs 448 + "dx" drop ! ir_reg_name_bit__regs 456 + "dl" drop ! ir_reg_name_bit__regs 464 + "dh" drop ! ir_reg_name_bit__regs 472 + 9 !
    ir_asm_text_clobbers__plain "mov" drop ! ir_asm_text_clobbers__plain 8 + "movzx" drop ! ir_asm_text_clobbers__plain 16 + "movsx" drop ! ir_asm_text_clobbers__plain 24 + "movsxd" drop ! ir_asm_text_clobbers__plain 32 + "movabs" drop ! ir_asm_text_clobbers__plain 40 + "lea" drop ! ir_asm_text_clobbers__plain 48 + "add" drop ! ir_asm_text_clobbers__plain 56 + "sub" drop ! ir_asm_text_clobbers__plain 64 + "adc" drop ! ir_asm_text_clobbers__plain 72 + "sbb" drop ! ir_asm_text_clobbers__plain 80 + "and" drop ! ir_asm_text_clobbers__plain 88 + "or" drop ! ir_asm_text_clobbers__plain 96 + "xor" drop ! ir_asm_text_clobbers__plain 104 + "not" drop ! ir_asm_text_clobbers__plain 112 + "neg" drop ! ir_asm_text_clobbers__plain 120 + "inc" drop ! ir_asm_text_clobbers__plain 128 + "dec" drop ! ir_asm_text_clobbers__plain 136 + "shl" drop ! ir_asm_text_clobbers__plain 144 + "shr" drop ! ir_asm_text_clobbers__plain 152 + "sar" drop ! ir_asm_text_clobbers__plain 160 + "sal" drop ! ir_asm_text_clobbers__plain 168 + "rol" drop ! ir_asm_text_clobbers__plain 176 + "ror" drop ! ir_asm_text_clobbers__plain 184 + "shld" drop ! ir_asm_text_clobbers__plain 192 + "shrd" drop ! ir_asm_text_clobbers__plain 200 + "test" drop ! ir_asm_text_clobbers__plain 208 + "cmp" drop ! ir_asm_text_clobbers__plain 216 + "bt" drop ! ir_asm_text_clobbers__plain 224 + "bts" drop ! ir_asm_text_clobbers__plain 232 + "btr" drop ! ir_asm_text_clobbers__plain 240 + "btc" drop ! ir_asm_text_clobbers__plain 248 + "bsf" drop ! ir_asm_text_clobbers__plain 256 + "bsr" drop ! ir_asm_text_clobbers__plain 264 + "lzcnt" drop ! ir_asm_text_clobbers__plain 272 + "tzcnt" drop ! ir_asm_text_clobbers__plain 280 + "popcnt" drop ! ir_asm_text_clobbers__plain 288 + "bswap" drop ! ir_asm_text_clobbers__plain 296 + "xchg" drop ! ir_asm_text_clobbers__plain 304 + "xadd" drop ! ir_asm_text_clobbers__plain 312 + "nop" drop ! ir_asm_text_clobbers__plain 320 + "andn" drop ! ir_asm_text_clobbers__plain 328 + "sarx" drop ! ir_asm_text_clobbers__plain 336 + "shlx" drop ! ir_asm_text_clobbers__plain 344 + "shrx" drop ! ir_asm_text_clobbers__plain 352 + "rorx" drop ! ir_asm_text_clobbers__plain 360 + "pdep" drop ! ir_asm_text_clobbers__plain 368 + "pext" drop ! ir_asm_text_clobbers__plain 376 + "blsi" drop ! ir_asm_text_clobbers__plain 384 + "blsr" drop ! ir_asm_text_clobbers__plain 392 + "bextr" drop ! ir_asm_text_clobbers__plain 400 + "imul" drop !
    ir_asm_text_clobbers__implicit "mul" drop ! ir_asm_text_clobbers__implicit 8 + 768 ! ir_asm_text_clobbers__implicit 16 + "div" drop ! ir_asm_text_clobbers__implicit 24 + 768 ! ir_asm_text_clobbers__implicit 32 + "idiv" drop ! ir_asm_text_clobbers__implicit 40 + 768 ! ir_asm_text_clobbers__implicit 48 + "cqo" drop ! ir_asm_text_clobbers__implicit 56 + 512 ! ir_asm_text_clobbers__implicit 64 + "cdq" drop ! ir_asm_text_clobbers__implicit 72 + 512 ! ir_asm_text_clobbers__implicit 80 + "cwd" drop ! ir_asm_text_clobbers__implicit 88 + 512 ! ir_asm_text_clobbers__implicit 96 + "cdqe" drop ! ir_asm_text_clobbers__implicit 104 + 256 ! ir_asm_text_clobbers__implicit 112 + "cwde" drop ! ir_asm_text_clobbers__implicit 120 + 256 ! ir_asm_text_clobbers__implicit 128 + "cbw" drop ! ir_asm_text_clobbers__implicit 136 + 256 ! ir_asm_text_clobbers__implicit 144 + "syscall" drop ! ir_asm_text_clobbers__implicit 152 + 258 ! ir_asm_text_clobbers__implicit 160 + "rdtsc" drop ! ir_asm_text_clobbers__implicit 168 + 768 ! ir_asm_text_clobbers__implicit 176 + "rdtscp" drop ! ir_asm_text_clobbers__implicit 184 + 770 ! ir_asm_text_clobbers__implicit 192 + "cpuid" drop ! ir_asm_text_clobbers__implicit 200 + 771 ! ir_asm_text_clobbers__implicit 208 + "cmpxchg" drop ! ir_asm_text_clobbers__implicit 216 + 256 ! ir_asm_text_clobbers__implicit 224 + "movsb" drop ! ir_asm_text_clobbers__implicit 232 + 14 ! ir_asm_text_clobbers__implicit 240 + "movsq" drop ! ir_asm_text_clobbers__implicit 248 + 14 ! ir_asm_text_clobbers__implicit 256 + "stosb" drop ! ir_asm_text_clobbers__implicit 264 + 10 ! ir_asm_text_clobbers__implicit 272 + "stosq" drop ! ir_asm_text_clobbers__implicit 280 + 10 ! ir_asm_text_clobbers__implicit 288 + "lodsb" drop ! ir_asm_text_clobbers__implicit 296 + 262 ! ir_asm_text_clobbers__implicit 304 + "lodsq" drop ! ir_asm_text_clobbers__implicit 312 + 262 ! ir_asm_text_clobbers__implicit 320 + "scasb" drop ! ir_asm_text_clobbers__implicit 328 + 10 ! ir_asm_text_clobbers__implicit 336 + "scasq" drop ! ir_asm_text_clobbers__implicit 344 + 10 ! ir_asm_text_clobbers__implicit 352 + "cmpsb" drop ! ir_asm_text_clobbers__implicit 360 + 14 ! ir_asm_text_clobbers__implicit 368 + "cmpsq" drop ! ir_asm_text_clobbers__implicit 376 + 14 !
    ir_clobbers__argreg 3 ! ir_clobbers__argreg 8 + 2 ! ir_clobbers__argreg 16 + 9 ! ir_clobbers__argreg 24 + 6 ! ir_clobbers__argreg 32 + 4 ! ir_clobbers__argreg 40 + 5 !
    ir_stress_forbid__n -2 !
    ir_stress_forbid__plain 8 + 1 ! ir_stress_forbid__plain 16 + 2 ! ir_stress_forbid__plain 24 + 3 ! ir_stress_forbid__plain 32 + 4 ! ir_stress_forbid__plain 40 + 5 ! ir_stress_forbid__plain 48 + 6 ! ir_stress_forbid__plain 56 + 7 ! ir_stress_forbid__plain 64 + 8 ! ir_stress_forbid__plain 72 + 9 !
    ir_stress_forbid__body 1 ! ir_stress_forbid__body 8 + 2 ! ir_stress_forbid__body 16 + 3 ! ir_stress_forbid__body 24 + 4 ! ir_stress_forbid__body 32 + 5 ! ir_stress_forbid__body 40 + 6 ! ir_stress_forbid__body 48 + 8 ! ir_stress_forbid__body 56 + 9 ! ir_stress_forbid__body 72 + 7 !
    ir_allocate__body_order 1 ! ir_allocate__body_order 8 + 2 ! ir_allocate__body_order 16 + 3 ! ir_allocate__body_order 24 + 4 ! ir_allocate__body_order 32 + 5 ! ir_allocate__body_order 40 + 6 ! ir_allocate__body_order 48 + 8 ! ir_allocate__body_order 56 + 9 ! ir_allocate__body_order 72 + 7 !
    ir_byte_of__names "rax" drop ! ir_byte_of__names 8 + "al" drop ! ir_byte_of__names 16 + "rbx" drop ! ir_byte_of__names 24 + "bl" drop ! ir_byte_of__names 32 + "rcx" drop ! ir_byte_of__names 40 + "cl" drop ! ir_byte_of__names 48 + "rdx" drop ! ir_byte_of__names 56 + "dl" drop ! ir_byte_of__names 64 + "rsi" drop ! ir_byte_of__names 72 + "sil" drop ! ir_byte_of__names 80 + "rdi" drop ! ir_byte_of__names 88 + "dil" drop ! ir_byte_of__names 96 + "r8" drop ! ir_byte_of__names 104 + "r8b" drop ! ir_byte_of__names 112 + "r9" drop ! ir_byte_of__names 120 + "r9b" drop ! ir_byte_of__names 128 + "r10" drop ! ir_byte_of__names 136 + "r10b" drop ! ir_byte_of__names 144 + "r11" drop ! ir_byte_of__names 152 + "r11b" drop ! ir_byte_of__names 160 + "r14" drop ! ir_byte_of__names 168 + "r14b" drop ! ir_byte_of__names 176 + "r15" drop ! ir_byte_of__names 184 + "r15b" drop !
    ir_emit_binary__ops 24 + "add" drop ! ir_emit_binary__ops 32 + "sub" drop ! ir_emit_binary__ops 40 + "imul" drop ! ir_emit_binary__ops 48 + "and" drop ! ir_emit_binary__ops 56 + "or" drop ! ir_emit_binary__ops 64 + "xor" drop !
    ir_flags_hold__logic "and " drop ! ir_flags_hold__logic 8 + "or " drop ! ir_flags_hold__logic 16 + "xor " drop !
    ir_flags_hold__arith "add " drop ! ir_flags_hold__arith 8 + "sub " drop ! ir_flags_hold__arith 16 + "neg " drop ! ir_flags_hold__arith 24 + "inc " drop ! ir_flags_hold__arith 32 + "dec " drop !
    ir_emit_insn__names 24 + "add" drop ! ir_emit_insn__names 32 + "sub" drop ! ir_emit_insn__names 48 + "and" drop ! ir_emit_insn__names 56 + "or" drop ! ir_emit_insn__names 64 + "xor" drop ! ir_emit_insn__names 40 + "imul" drop !
    ir_emit_insn__argreg 3 ! ir_emit_insn__argreg 8 + 2 ! ir_emit_insn__argreg 16 + 9 ! ir_emit_insn__argreg 24 + 6 ! ir_emit_insn__argreg 32 + 4 ! ir_emit_insn__argreg 40 + 5 !
    ir_emit_insn__ops "shl" drop ! ir_emit_insn__ops 8 + "shr" drop ! ir_emit_insn__ops 16 + "sar" drop !
    ir_emit_insn__moves "cmovg" drop ! ir_emit_insn__moves 8 + "cmovl" drop ! ir_emit_insn__moves 16 + "cmova" drop ! ir_emit_insn__moves 24 + "cmovb" drop !
    ir_emit_insn__ops_2 "add" drop ! ir_emit_insn__ops_2 8 + "sub" drop ! ir_emit_insn__ops_2 16 + "and" drop ! ir_emit_insn__ops_2 24 + "or" drop ! ir_emit_insn__ops_2 32 + "xor" drop !
    ir_lower_word__argreg 3 ! ir_lower_word__argreg 8 + 2 ! ir_lower_word__argreg 16 + 9 ! ir_lower_word__argreg 24 + 6 ! ir_lower_word__argreg 32 + 4 ! ir_lower_word__argreg 40 + 5 !
    x86_size_word__words "byte" drop ! x86_size_word__words 8 + 8 ! x86_size_word__words 16 + "word" drop ! x86_size_word__words 24 + 16 ! x86_size_word__words 32 + "dword" drop ! x86_size_word__words 40 + 32 ! x86_size_word__words 48 + "qword" drop ! x86_size_word__words 56 + 64 ! x86_size_word__words 64 + "tword" drop ! x86_size_word__words 72 + 80 ! x86_size_word__words 80 + "oword" drop ! x86_size_word__words 88 + 128 ! x86_size_word__words 96 + "yword" drop ! x86_size_word__words 104 + 256 ! x86_size_word__words 112 + "zword" drop ! x86_size_word__words 120 + 512 !
    x86_prefix_word__words "lock" drop ! x86_prefix_word__words 8 + 2 ! x86_prefix_word__words 16 + 2 ! x86_prefix_word__words 24 + "rep" drop ! x86_prefix_word__words 32 + 1 ! x86_prefix_word__words 40 + 3 ! x86_prefix_word__words 48 + "repe" drop ! x86_prefix_word__words 56 + 1 ! x86_prefix_word__words 64 + 4 ! x86_prefix_word__words 72 + "repz" drop ! x86_prefix_word__words 80 + 1 ! x86_prefix_word__words 88 + 4 ! x86_prefix_word__words 96 + "repne" drop ! x86_prefix_word__words 104 + 1 ! x86_prefix_word__words 112 + 5 ! x86_prefix_word__words 120 + "repnz" drop ! x86_prefix_word__words 128 + 1 ! x86_prefix_word__words 136 + 5 ! x86_prefix_word__words 144 + "xacquire" drop ! x86_prefix_word__words 152 + 1 ! x86_prefix_word__words 160 + 6 ! x86_prefix_word__words 168 + "xrelease" drop ! x86_prefix_word__words 176 + 1 ! x86_prefix_word__words 184 + 7 ! x86_prefix_word__words 192 + "bnd" drop ! x86_prefix_word__words 200 + 1 ! x86_prefix_word__words 208 + 8 ! x86_prefix_word__words 216 + "nobnd" drop ! x86_prefix_word__words 224 + 1 ! x86_prefix_word__words 232 + 9 ! x86_prefix_word__words 240 + "wait" drop ! x86_prefix_word__words 256 + 1 ! x86_prefix_word__words 264 + "a16" drop ! x86_prefix_word__words 272 + 5 ! x86_prefix_word__words 280 + 10 ! x86_prefix_word__words 288 + "a32" drop ! x86_prefix_word__words 296 + 5 ! x86_prefix_word__words 304 + 11 ! x86_prefix_word__words 312 + "a64" drop ! x86_prefix_word__words 320 + 5 ! x86_prefix_word__words 328 + 12 ! x86_prefix_word__words 336 + "asp" drop ! x86_prefix_word__words 344 + 5 ! x86_prefix_word__words 352 + 13 ! x86_prefix_word__words 360 + "o16" drop ! x86_prefix_word__words 368 + 4 ! x86_prefix_word__words 376 + 14 ! x86_prefix_word__words 384 + "o32" drop ! x86_prefix_word__words 392 + 4 ! x86_prefix_word__words 400 + 15 ! x86_prefix_word__words 408 + "o64" drop ! x86_prefix_word__words 416 + 4 ! x86_prefix_word__words 424 + 16 ! x86_prefix_word__words 432 + "osp" drop ! x86_prefix_word__words 440 + 4 ! x86_prefix_word__words 448 + 17 ! x86_prefix_word__words 456 + "{rex}" drop ! x86_prefix_word__words 464 + 6 ! x86_prefix_word__words 472 + 18 ! x86_prefix_word__words 480 + "{vex}" drop ! x86_prefix_word__words 488 + 6 ! x86_prefix_word__words 496 + 19 ! x86_prefix_word__words 504 + "{vex2}" drop ! x86_prefix_word__words 512 + 6 ! x86_prefix_word__words 520 + 20 ! x86_prefix_word__words 528 + "{vex3}" drop ! x86_prefix_word__words 536 + 6 ! x86_prefix_word__words 544 + 21 ! x86_prefix_word__words 552 + "{evex}" drop ! x86_prefix_word__words 560 + 6 ! x86_prefix_word__words 568 + 22 ! x86_prefix_word__words 576 + "es" drop ! x86_prefix_word__words 584 + 3 ! x86_prefix_word__words 592 + 23 ! x86_prefix_word__words 600 + "cs" drop ! x86_prefix_word__words 608 + 3 ! x86_prefix_word__words 616 + 24 ! x86_prefix_word__words 624 + "ss" drop ! x86_prefix_word__words 632 + 3 ! x86_prefix_word__words 640 + 25 ! x86_prefix_word__words 648 + "ds" drop ! x86_prefix_word__words 656 + 3 ! x86_prefix_word__words 664 + 26 ! x86_prefix_word__words 672 + "fs" drop ! x86_prefix_word__words 680 + 3 ! x86_prefix_word__words 688 + 27 ! x86_prefix_word__words 696 + "gs" drop ! x86_prefix_word__words 704 + 3 ! x86_prefix_word__words 712 + 28 !
    x86_disp8n__fv_n 16 u8! x86_disp8n__fv_n 1 + 32 u8! x86_disp8n__fv_n 2 + 64 u8! x86_disp8n__fv_n 3 + 4 u8! x86_disp8n__fv_n 4 + 4 u8! x86_disp8n__fv_n 5 + 4 u8! x86_disp8n__fv_n 6 + 16 u8! x86_disp8n__fv_n 7 + 32 u8! x86_disp8n__fv_n 8 + 64 u8! x86_disp8n__fv_n 9 + 8 u8! x86_disp8n__fv_n 10 + 8 u8! x86_disp8n__fv_n 11 + 8 u8!
    x86_disp8n__hv_n 8 u8! x86_disp8n__hv_n 1 + 16 u8! x86_disp8n__hv_n 2 + 32 u8! x86_disp8n__hv_n 3 + 4 u8! x86_disp8n__hv_n 4 + 4 u8! x86_disp8n__hv_n 5 + 4 u8!
    x86_disp8n__dup_n 8 u8! x86_disp8n__dup_n 1 + 32 u8! x86_disp8n__dup_n 2 + 64 u8!
end
