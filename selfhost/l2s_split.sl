# Of l2s.sl, the compiler: the stack checks beside the making of the code.
#
# The checks of a program without a mistake change nothing in its code, so a big
# one's run while the code is made: the process forks when they are to begin.  The
# child makes the code and holds back all it writes, files too; the parent
# checks.  Nothing told: the child is let go on, and the parent ends as it does.
# Something told: the child is stopped, and the parent makes the code after
# that, as it does alone.
#
# L2_SPLIT: the fewest definitions of a program for it (0: never).

const SPLIT_WORDS 5000

global split-pid        # the other, for the one that checks
global split-told       # (Told) what was told before

# A processor is free: fewer threads run or wait for one now than there are
# (/proc/loadavg's "running/all"; not there: as the processors say).
[*] -> [* | bool]
word processor-free?
    np-cpus 64 halloc
    let cpus buf in
        cpus 2 < if buf hfree 0 ret end
        "/proc/loadavg\0" drop 0 0 syscall.open
        dup 0 < if drop buf hfree 1 ret end
        dup buf 63 syscall.read swap syscall.close drop
        0 max let n in
            buf n '/' index_of_byte
            let slash in
                slash 0 < if buf hfree 1 ret end
                slash
                while dup 0 > and-if dup 1 - buf + u8@ '0' >= end do 1 - end
                buf over + slash rot - parse_int not if drop 1 end
            end
        end
        buf hfree
        cpus <
    end
end

# The program is a big one that is only built, by this process alone, with another
# processor to do it on.
[*] -> [* | bool]
word split-wanted?
    "L2_SPLIT" env-value dup if dup strlen parse_int not if drop SPLIT_WORDS end else drop SPLIT_WORDS end
    let least in
        least 1 < nwords @ least < or if 0 ret end
    end
    opt-nofx @ opt-lib @ or opt-eff @ or opt-ir @ or opt-noart @ or opt-run @ or opt-dbg @ or if 0 ret end
    opt-watch @ opt-repl @ or opt-ctmain @ or opt-leak @ or opt-prev @ or opt-cfg @ or opt-build @ or if 0 ret end
    # (-O3: nearly all of the time is the optimizer's, which both would take memory for)
    opt-o3 @ opt-irrep @ or opt-irdump @ or opt-dfmt @ or opt-cov @ or mod-on @ or dg-errs @ or rc-off @ or if 0 ret end
    vb-level tr @ or "--check" given? or mem-fd @ 0 >= or out-path @ 0 == or asm-out @ or if 0 ret end
    "program.checked" ev-wanted? "program.emitted" ev-wanted? or "program.built" ev-wanted? or
    "emit.section" ev-wanted? or "word.compile.end" ev-wanted? or "compile.diagnostic" ev-wanted? or if 0 ret end
    # (asked for by name: whatever else runs)
    "L2_SPLIT" env-value or-if processor-free? end 0 !=
end

# Where the stack checks begin.
[*] -> [*]
word split-begin
    0 split-as!
    split-wanted? not if ret end
    Told.size 8 + halloc dup split-told! check-mark
    split-told @ Told.size +
    let ends in
        ends 0x80000 syscall.pipe2 0 < if ret end
        syscall.fork
        dup 0 < if
            drop ends i32@ syscall.close drop ends 4 + i32@ syscall.close drop ret
        end
        dup if
            split-pid! 2 split-as!
            ends i32@ syscall.close drop
            ends 4 + i32@ split-fd!
        else
            drop
            # (stopped when the other ends: PR_SET_PDEATHSIG)
            1 9 0 0 0 syscall.prctl drop
            1 split-as! 1 split-held!
            ends 4 + i32@ syscall.close drop
            ends i32@ split-fd!
        end
    end
end

# The checks are done: nothing told, the other goes on, and this one ends as it
# does; else this one goes on alone.
[*] -> [*]
word split-decide
    split-as @ 2 != if ret end
    Told.size halloc dup check-mark
    let now in
        now split-told @ Told.size memeq
        now hfree
    end
    0 let same status in
        same if split-fd @ "g" syscall.write drop else split-pid @ 9 syscall.kill drop end
        split-fd @ syscall.close drop
        begin split-pid @ &status 0 0 syscall.wait4 -4 != if break end again
        0 split-as!
        same not if ret end
        status 0x7f band dup if 128 + else drop status 8 shr 0xff band end syscall.exit_group drop
    end
end
