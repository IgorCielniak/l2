# The steps the optimizer takes with a word in the SSA form: a list of names (ir-steps-text,
# l2s_meta.sl), which the program may have changed (ct-optimizer-set-steps).  Each is a word
# [* | b:IrBuilder] -> [*]: the compiler's own and the program's come the same way.

struct IrStep
    field run ptr   # (0: the program's)
    field own Entry*        # the program's word
    field again int         # the number of the [ ] it is in (0: none)
    field due int           # its place in IrBuilder.clean, with the steps in a [ ] (-1: none)
    field name ptr
end

global ir-steps:IrStep      # the steps, how many, the room
global ir-steps-n
global ir-steps-cap
global ir-step-def:Definition  # the definition at hand

# The program's laws used, when it has any.
[* | b:IrBuilder] -> [*]
word ir_laws_step vl-rules-n @ if ir-step-def@ ir_laws else drop end end

# Loops unrolled, and what that leaves made smaller.
[* | b:IrBuilder] -> [*]
word ir_unroll_step
    let b in
        b ir_unroll_hot if
            b ir_merge_blocks
            b ir_simplify_params
            b ir_fold_known
            b ir_add_chains
            b ir_gvn
            b ir_drop_dead_params
            b ir_drop_unused
        end
    end
end

# The word of the compiler's step of that name (0: none).
[*, addr:ptr | n:int] -> [* | run:ptr]
word ir_step_word
    match
        ["ir_laws"] => &ir_laws_step
        ["ir_unroll_hot"] => &ir_unroll_step
        ["ir_close_loops"] => &ir_close_loops
        ["ir_count_loops"] => &ir_count_loops
        ["ir_drop_dead_params"] => &ir_drop_dead_params
        ["ir_drop_dead_puts"] => &ir_drop_dead_puts
        ["ir_drop_dead_stores"] => &ir_drop_dead_stores
        ["ir_drop_same_puts"] => &ir_drop_same_puts
        ["ir_drop_unused"] => &ir_drop_unused
        ["ir_dup_returns"] => &ir_dup_returns
        ["ir_fold_addresses"] => &ir_fold_addresses
        ["ir_fold_known"] => &ir_fold_known
        ["ir_forward_puts"] => &ir_forward_puts
        ["ir_fuse_bounds"] => &ir_fuse_bounds
        ["ir_gvn"] => &ir_gvn
        ["ir_hoist_common"] => &ir_hoist_common
        ["ir_hoist_join_ops"] => &ir_hoist_join_ops
        ["ir_hoist_pure"] => &ir_hoist_pure
        ["ir_if_convert"] => &ir_if_convert
        ["ir_known_branches"] => &ir_known_branches
        ["ir_licm"] => &ir_licm
        ["ir_loop_recursion"] => &ir_loop_recursion
        ["ir_merge_blocks"] => &ir_merge_blocks
        ["ir_pre_loads"] => &ir_pre_loads
        ["ir_prune_unreachable"] => &ir_prune_unreachable
        ["ir_regroup_sums"] => &ir_regroup_sums
        ["ir_rotate_loops"] => &ir_rotate_loops
        ["ir_simplify_flags"] => &ir_simplify_flags
        ["ir_simplify_params"] => &ir_simplify_params
        ["ir_sink_adjs"] => &ir_sink_adjs
        ["ir_sink_cold"] => &ir_sink_cold
        ["ir_sink_counts"] => &ir_sink_counts
        ["ir_sink_loads"] => &ir_sink_loads
        ["ir_split_branches"] => &ir_split_branches
        ["ir_thread_jumps"] => &ir_thread_jumps
        ["ir_thread_known"] => &ir_thread_known
        ["ir_thread_tests"] => &ir_thread_tests
        [_] => 0
    end
end

# A step at the end of the list.
[*, name:any, group:int | due:int] -> [*]
word ir_step_add
    let name group due in
        ir-steps ir-steps-n ir-steps-cap IrStep.size sr-room
        ir-steps@ ir-steps-n @ IrStep.[] let p:IrStep in
            p IrStep.size 0 fill-bytes
            name str-text let a n in
                a n ir_step_word p.run!
                p.run@ 0 == if a n find-name p.own! end
                n 1 + halloc let z in z a n memmove z n + 0 u8! z p.name! end
            end
            group p.again! due p.due!
        end
        ir-steps-n 1 +!
    end
end

# The list read: the steps in a [ ] are told apart by `clean`, each name once.
[*] -> [*]
word ir_steps_make
    ir-steps-own @ dup 0 == if drop ir-steps-list end 0 let l:CtList groups in
        l.count@ for i in
            l i list-at let v:Value in
                v.kind@ 2 == if
                    1 groups+!
                    v.payload@ let g:CtList in
                        g.count@ for j in
                            g j list-at Value.payload@ groups j 16 < if j else -1 end ir_step_add
                        end
                    end
                else
                    v.payload@ 0 -1 ir_step_add
                end
            end
        end
    end
    # (the one after a [ ] that is in it too: nothing was changed since)
    ir-steps-n @ for i in
        ir-steps@ i IrStep.[] let p:IrStep in
            i 0 > and-if p.again@ 0 == end and-if ir-steps@ i 1 - IrStep.[] IrStep.again@ 0 != end if
                ir-steps@ i 1 - IrStep.[] let q:IrStep in
                    i for j in
                        ir-steps@ j IrStep.[] let r:IrStep in
                            r.again@ q.again@ == and-if r.run@ p.run@ == end and-if r.run@ 0 != end if r.due@ p.due! end
                        end
                    end
                end
            end
        end
    end
end

# The step taken: the program's word as compile-time code.
[*, b:IrBuilder | step:IrStep] -> [*]
word ir_step_take
    let b:IrBuilder p:IrStep in
        p.run@ let run in run if b run call ret end end
        ct-sp@ let depth:Value in
            0 b cpush p.own@ ct-call
            ct-sp@ depth != if
                ct-tb-n @ let s in
                    "[ct-argument-invalid] the optimizer's step '" tb-append p.own@ dup Entry.name@ swap Entry.name_len@ tb-append
                    "' takes the word's form, one cell, and leaves nothing" tb-append
                    s tb-take str-text fail-tok
                end
            end
        end
        # (what it did is not known: every step is due)
        b.changes.addr 1 +!
        b ir-step-def@ Definition.name@ p.name@ ir_verify
    end
end

# All steps taken with the word.  For a law's side only those that make its
# values (1 left: no more is to be done with it).
[*, b:IrBuilder, def:Definition | law:bool] -> [* | done:bool]
word ir_run_steps
    0 0 0 let b:IrBuilder def law i start round in
        def ir-step-def!
        ir-steps-n @ 0 == if ir_steps_make end
        while i ir-steps-n @ < do
            ir-steps@ i IrStep.[] let p:IrStep in
                p.name@ ir_pass_off not and-if p.due@ 0 < or-if b p.due@ ir_due? end end if
                    law not or-if p.own@ 0 == end if b p ir_step_take end
                    p.due@ 0 >= if b p.due@ ir_ran end
                end
                law and-if p.run@ &ir_gvn == end if 1 ret end
                1 i+!
                # (a [ ]'s last: from its first again)
                p.again@ and-if i ir-steps-n @ == or-if ir-steps@ i IrStep.[] IrStep.again@ p.again@ != end end if
                    1 round+!
                    round 3 < if start i! else 0 round! end
                elif p.again@ 0 == if i start! end
            end
        end
        0
    end
end
