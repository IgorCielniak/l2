# Of l2s.sl, the compiler: the log of a definition's operations, written as it is read:
# the checks follow it, and compile-time code asks for it (ct-def-body).

var lg-n                        # the log's bytes
var lg-mute                     # > 0: a body copied (a const's, an inline word's)
var lg-on                       # a definition of the program's is logged
table lg-buf 0x10000000         # (a mapping of its own, lg-log-init: the match guards' ops in the
                                # first 8 MiB, lg-guards, then the definitions'; its slot's 256 MiB
                                # in the region when that cannot be mapped)
var lg-buf-cell
# (the guard page at the end of the log's own mapping: 0 without one)
var lg-guard-page
table lg-pend 0x4000000         # labels not logged: the next one logged is theirs
var lg-npend
var lg-start                    # where the definition's ops begin
var lg-gn                       # the guards' ops: from 24 MiB into the log
# (set once an op did not fit in the log: a definition whose ops are
# not all there is no logged one, and the stack effect check reads its
# comment, as of one not logged)
var lg-full
var lg-lim                      # where the ops being logged must end
table lg-mt 0x4000000           # matches: the cells tested, the first and last
var lg-mtn                      # guard (each: the next, its ops' start and end)

# An op logged.
[*, kind:int, a:int, n:int, line:int | column:int] -> [*]
word lg-at
    let k a n l c in
        lg-on @ lg-mute @ 0 == and lg-n @ lg-lim @ >= and if lg-full 1 ! end
        lg-on @ lg-mute @ 0 == and lg-n @ lg-lim @ < and if
            # (the op's text, when its record lacks it: --preview and
            # ct-def-body read it)
            pv-side-set
            lg-buf lg-n @ +
            let r:LogOp in
                k r.kind! a r.a! n r.n! l r.line! c r.col! file @ r.file!
            end
            lg-n lg-n @ LogOp.size + !
            k 6 == n 0 == and if a lg-unpend end
        end
        pv-pend 0 !
    end
end

# An op at the token (one compile-time code injected: at the place of
# the token it was).
[*, kind:int, a:any | n:int] -> [*]
word lg-op
    lg-on @ ao-n @ 0 > and if tok @ ao-find else 0 end
    dup if
        dup Origin.kind@ 0 == if
            # (in the file the token is from)
            Origin.from@ as TokenValue let t:TokenValue in
                file @ t.file@ dup if file over ! end drop
                let f in t.line@ t.col@ lg-at file f ! end
            end
            ret
        end
    end
    drop
    # (a macro's text: where the token's text was copied from, a macro
    # argument's place, in the reader's file)
    lg-on @ if
        file @ if tok @ file @ File.start@ >= tok @ file @ File.end@ < and else 1 end not if
            tok @ addr-place
            let pf pa in
                pf file @ == if pf pa file-line-of pa col-of lg-at ret end
                # (another file's macro: at its call)
                pf if
                    tok @ xr-origin
                    dup and-if dup addr-file file @ == end if
                        pa! file @ pa file-line-of pa col-of lg-at ret
                    end
                    drop
                end
            end
        end
    end
    tok-line @ tok-column lg-at
end

# An op going to a label of the compiler's (or placing it).
[*, kind:int | label:any] -> [*]
word lg-lab 0 lg-op end

# The labels skipped are this one.
[* | label:int] -> [*]
word lg-unpend
    let to in
        0
        let i in
            while i lg-npend @ < do
                i 8 * lg-pend + @
                let from in
                    lg-start @
                    let p:LogOp in
                        while p lg-buf lg-n @ + < do
                            p.kind@ is? [4 | 5] p.n@ 0 == and p.a@ from == and if
                                to p.a!
                            end
                            LogOp.size p+!
                        end
                    end
                end
                1 i+!
            end
        end
        lg-npend 0 !
    end
end

# Where the definitions' ops start in the log, a whole number of ops:
# the match guards' are below it.
[*] -> [* | n:int]
inline word lg-guards 0x7fffe0 end

# The log made ready: the definitions' ops from lg-guards on, up to near
# the end of a mapping of its own (its pages given as they are used): of
# 1 TiB, else 64 GiB, else 4 GiB, else its slot in the region.
[*] -> [*]
word lg-log-init
    lg-n @ lg-guards < if lg-n lg-guards ! end
    lg-lim 0xfff0000 !
    0x10000000000 lg-map-try if ret end
    0x1000000000 lg-map-try if ret end
    0x100000000 lg-map-try drop
end

# The log moved to a mapping of that size of its own (it has no ops yet),
# its last page a guard: 0 when it cannot be mapped.
[* | size:int] -> [* | ok:bool]
word lg-map-try
    let n in
        n own-map
        let a in
            a 0 < if 0 ret end
            # (left out of a core dump: a crash's dump walks none of it)
            a n 16 syscall.madvise drop
            lg-buf-cell a !
            lg-guard-page a n + 4096 - !
            lg-guard-page @ 4096 0 syscall.mprotect drop
            lg-lim n 0x10000 - !
            # (and the texts beside the ops, a cell each: pv-ensure's else)
            n 6 / own-map
            dup 0 < if drop else
                dup n 6 / 16 syscall.madvise drop
                pv-side swap ! pv-sidec n 48 / !
            end
            1
        end
    end
end

# A guard read, its ops logged apart (below lg-guards in the log)
# and kept with the match.
[* | match:MatchCells] -> [*]
word lg-guard
    lg-n @ lg-start @ lg-npend @ lg-lim @
    let m:MatchCells sn ss sp sl in
        lg-n lg-gn @ ! lg-start lg-buf lg-n @ + ! lg-npend 0 ! lg-lim lg-guards LogOp.size - !
        lg-n @
        let gs in
            2 block-body 6 expect
            lg-mt lg-mtn @ MatchGuard.[]
            let g:MatchGuard in
                0 g.next! gs g.ops! lg-n @ g.ops_end!
                lg-mtn lg-mtn @ 3 + !
                m.first@ 0 == if g m.first! else m.last@ g MatchGuard.next! end
                g m.last!
            end
            lg-gn lg-n @ !
        end
        lg-n sn ! lg-start ss ! lg-npend sp ! lg-lim sl !
    end
end

# __with_leave, once for each of n frames.
[* | n:int] -> [*]
word lg-leaves
    for 3 "__with_leave" lg-op end
end

# An op of no value at the token.
[* | kind:int] -> [*]
word lg-op0 0 0 lg-op end

# A word called (not a macro, a const, or an immediate word or macro run
# while the definition is read).
[* | entry:Entry] -> [*]
word lg-call
    dup Entry.flags@ 3 band swap Entry.kind@
    let imm k in
        k is? [1 | 4 | 5] k 6 == imm and or not if
            3 tok @ tok-len @ lg-op
        end
    end
end

# A const's value (its token), as a literal at its definition.
[* | entry:Entry] -> [*]
word lg-const
    let e:Entry in
        lg-on @ lg-mute @ 0 == and if
            tok @ u8@ '"' == if
                tok @ tok-len @ pv-string-text pv-pend-set
                2 0 0
            elif tok @ u8@ '\'' == if
                1 char-value 0
            else
                parse-number if 1 swap 0 else drop pv-const-text ft-ev 2 ! 16 tok @ u8@ dup '&' != swap '{' != and
                    # (n: 1 for a word, whose value's kind is not known here)
                    parse-float nip 0 == end
            end
            e.body_x@ 47 shr tok-column file @
            let k v n l c f in
                file e.body_x@ 0x7fffffffffff band !
                k v n l c lg-at
                file f !
            end
            # (one without a kind stays the literal it is)
            2 e kc-get dup if 0 0 0 kd-note else 2drop end
        end
    end
end

# Its ops logged from here when it is the program's.
[* | entry:Entry] -> [* | saved:int]
word lg-begin
    lg-on @ lg-mute @
    let e on mu in
        ft-begin
        lg-mute 0 !
        # (a definition of a text the compiler made, not in a file, is
        # not: its place is where the text came from)
        lg-on 1 ! lg-npend 0 ! kd-own e ! e fx-forget
        e lw-rec lg-buf lg-n @ + Def.ops!
        lg-start lg-buf lg-n @ + !
        on mu 16 shl bor
    end
end

# Its ops' end.
[*, entry:Entry | saved:int] -> [*]
word lg-end
    let e sv in
        cp-n @ if e cp-own end
        lg-on @ if
            e lw-rec
            let r:Def in
                lg-buf lg-n @ + r.ops_end!
                lg-full @ not r.logged!
            end
        end
        lg-on sv 0xffff band ! lg-mute sv 16 shr !
    end
end

# The `#: [*, a | b]` comments of the texts read, ascending in a file.
struct Checkpoint
    field at ptr            # the address of the '#'
    field file File*
    field own Entry*        # the definition it is in
    field op int            # the op it stands before (from 1; 0: not known)
    field seen int          # the walk came by
end

global cp-tab
global cp-n
global cp-c
global cp-any           # the definition being walked has some

[* | i:int] -> [* | rec:Checkpoint]
inline word cp-at Checkpoint.size * cp-tab @ + end

# A checkpoint at addr of the file read, unless it was read before (a look
# ahead reads a text twice).
[* | addr:ptr] -> [*]
word cp-note
    let at in
        file @ 0 == if ret end
        at file @ File.start@ < at file @ File.end@ >= or if ret end
        cp-n @ let i in
            while i 0 > do
                -1 i+!
                i cp-at Checkpoint.file@ file @ == if i cp-at Checkpoint.at@ at >= if ret end break end
            end
        end
        cp-tab cp-n cp-c Checkpoint.size sr-room
        cp-n @ cp-at
        let r:Checkpoint in at r.at! file @ r.file! 0 r.own! 0 r.op! 0 r.seen! end
        cp-n cp-n @ 1 + !
    end
end

# The definition's end was read: the checkpoints in it are its.
[* | entry:Entry] -> [*]
word cp-own
    let e in
        e lw-rec dup Def.shown@ swap Def.file@
        let from f in
            from 0 == if ret end
            cp-n @ for i in
                i cp-at
                let r:Checkpoint in
                    r.file@ f == r.at@ from > and r.at@ cur @ < and r.own@ 0 == and if e r.own! end
                end
            end
        end
    end
end
