# Of l2s.sl, the compiler: the team at work (see l2s_team.sl): who is in it, what each of
# them does, and its code put together.

const TEAM_SLOTS 400        # the fewest slots for it

# The build is a plain one at -O3, of many words, with processors free for more than one
# process (or as many as L2_JOBS says): how many (0: none but this).
[*] -> [* | n:int]
word team-size
    opt-o3 @ ssa-on? and not if 0 ret end
    opt-lib @ opt-ir @ or opt-annot @ or opt-pgo @ or opt-prof @ or opt-ch @ or opt-cov @ or opt-leak @ or if 0 ret end
    opt-rs @ opt-ds @ or opt-irrep @ or opt-irdump @ or opt-prev @ or opt-cfg @ or opt-repl @ or if 0 ret end
    # (mem-fd: the compiler's memory is one with that of the process that runs C functions)
    vb-level tr@ or rc-plain? not or mem-fd @ 0 >= or if 0 ret end
    "word.compile.end" ev-wanted? "emit.section" ev-wanted? or "compile.diagnostic" ev-wanted? or if 0 ret end
    "L2_JOBS" env-value dup if dup strlen parse_int not if drop 1 end
    else drop rc-ns @ TEAM_SLOTS < if 0 else processors-free 1 + end end
    TEAM_MOST min dup 2 < if drop 0 end
end

# What a process may not add to alone: what is told, and the data the code names by number.
[*] -> [* | n:int]
word team-told
    dg-n @ dg-errs @ + dg-warns @ + flt-n @ + nstrings @ + nbss @ + nalias @ + kept-n @ + nwords @ + il-nn @ + il-vn @ +
end

# Memory the team shares (0: there is none).
[* | bytes:int] -> [* | addr:ptr]
word team-map
    # (0x4021: MAP_NORESERVE, MAP_ANONYMOUS, MAP_SHARED)
    0 swap 3 0x4021 -1 0 syscall.mmap dup 0 < if drop 0 end as ptr
end

# The team's memory made, for n: 0 when there is not enough.
[* | n:int] -> [* | made:bool]
word team-memory
    let n in
        Team.size nwords @ 8 / 1 + 8 * + rc-ns @ TeamSlot.size * + pl-cands IntVec.len@ 24 * + 64 +
        team-map let m in
            m 0 == if 0 ret end
            m as Team team-mem!
            m Team.size + dup team-owner! nwords @ 8 / 1 + 8 * +
            dup as TeamSlot team-slots! rc-ns @ TeamSlot.size * +
            dup pl-dropped! pl-cands IntVec.len@ 1 + 8 * + pl-masks!
        end
        n for i in TEAM_TEXT team-map dup team-texts i 8 * + swap ! 0 == if 0 ret end end
        # (words whose bodies the setup has made already: every one has them)
        0 let k in
            pl-callees@ if
                pl-cands IntVec.len@ for i in
                    pl-recheck@ i 8 * + @ not if
                        k n % 1 + 1 k+! let who in
                            pl-cands IntVec.data@ i 8 * + @ as Definition Definition.l2s_entry@ as Entry entry-number team-owner@ + who u8!
                        end
                    end
                end
            end
        end
        1
    end
end

# The team's memory given back; no team.
[*] -> [*]
word team-end
    TEAM_MOST for i in
        team-texts i 8 * + dup @ dup if TEAM_TEXT syscall.munmap drop 0 ! else 2drop end
    end
    0 team-n swap ! 0 team-me swap !
    0 pl-dropped! 0 pl-masks!
end

# A child's work: its words' code, into its own part of the shared memory.
[*, blocks:int | me:int] -> [*]
word team-work
    let blocks me in
        # (stopped when the one that forked ends: PR_SET_PDEATHSIG; it tells nothing itself)
        1 9 0 0 0 syscall.prctl drop
        "/dev/null\0" drop 1 0 syscall.open let none in none 1 syscall.dup2 drop none 2 syscall.dup2 drop end
        team-me me !
        obuf team-texts me 1 - 8 * + @ ! on 0 !
        team-told let told in
            ssa-setup
            slot-no @ 0 let no i in
                while i rc-ns @ < do
                    rc-slots@ i CodeSlot.[] let s:CodeSlot in
                        s.entry@ Entry.label@ 0 >= if
                            1 no+!
                            s.entry@ team-mine? if slot-no no ! s i blocks team-slot end
                        end
                    end
                    1 i+!
                end
            end
            team-told told != if 3 syscall.exit_group drop end
        end
        0 syscall.exit_group drop
    end
end

# A slot's code, and what is to be known of it, noted in team-slots.
[*, slot:CodeSlot, i:int | blocks:int] -> [*]
word team-slot
    dce-nb 0 !
    on @ 15 + -16 band on over !
    let s:CodeSlot i blocks at in
        s i blocks slot-write
        team-slots@ i TeamSlot.[] let r:TeamSlot in
            team-me @ r.who! at r.at! on @ at - r.len! dce-nb @ r.blocks!
            s.entry@ Entry.label@ at - r.label!
            s.entry@ ad-rec dup if AsmDecl.wrat@ dup 0 >= if at - end else drop -1 end r.wrat!
        end
        # (its blocks after it: the places from its start, and whether it is the register body's)
        on @ 15 + -16 band on over ! obuf @ + let to in
            dce-nb @ for b in
                dce-blk@ b CodeBlock.[] to b CodeBlock.[] let r:CodeBlock w:CodeBlock in
                    r.entry@ w.entry! r.start@ at - w.start! r.end@ at - w.end! r.on@ w.on!
                    dce-rb @ r.entry@ entry-number 8 * + @ b 1 + == w.gone!
                end
            end
            on on @ dce-nb @ CodeBlock.size * + !
        end
    end
end

# The words' code made by a team, put together from start on as one process writes it (0: no
# team, or one of it failed: nothing is written).
[* | blocks:int] -> [* | done:bool]
word team-write
    team-size dup 0 == if 2drop 0 ret end
    let blocks n in
        ssa-setup-begin
        n team-memory not if team-end 0 ret end
        team-n n !
        0 1 0 let lead ok k in
            while k n < do
                syscall.fork let pid in
                    pid 0 == if 0 lead syscall.setpgid drop blocks k 1 + team-work end
                    pid 0 < if 0 ok! break end
                    lead 0 == if pid lead! end
                    pid lead syscall.setpgid drop
                end
                1 k+!
            end
            ok not lead 0 > and if lead neg 9 syscall.kill drop end
            0 let status in
                while k 0 > do
                    lead neg &status 0 0 syscall.wait4
                    dup -4 == if drop continue end
                    0 < if 0 ok! break end
                    status 0xffffffff band 0 != ok and if 0 ok! lead neg 9 syscall.kill drop end
                    -1 k+!
                end
            end
            ok not if team-end 0 ret end
        end
        team-merge
        team-end
        ssa-ready 1 !
        1
    end
end

# The slots' code from where the team left it, with the text between them.
[*] -> [*]
word team-merge
    0 0 let prev i in
        while i rc-ns @ < do
            rc-slots@ i CodeSlot.[] team-slots@ i TeamSlot.[] let s:CodeSlot r:TeamSlot in
                code prev + s.start@ prev - put-bytes
                s.entry@ Entry.label@ 0 >= if
                    slot-no slot-no @ 1 + !
                    team-texts r.who@ 1 - 8 * + @ r.at@ + on @ let from at in
                        from r.len@ put-bytes
                        from r.len@ + 15 + -16 band r.blocks@ for b in
                            dup b CodeBlock.[] let w:CodeBlock in
                                w.entry@ w.start@ at + w.gone@ if dce-rblock-new else dce-block-begin end
                                dce-blk@ dce-nb @ 1 - CodeBlock.[] let b:CodeBlock in w.end@ at + b.end! w.on@ b.on! end
                            end
                        end drop
                        dce-cur 0 !
                        s.entry@ r.label@ at + Entry.label!
                        r.wrat@ 0 >= if s.entry@ ad-rec r.wrat@ at + AsmDecl.wrat! end
                    end
                end
                s.end@ prev!
            end
            1 i+!
        end
    end
end
