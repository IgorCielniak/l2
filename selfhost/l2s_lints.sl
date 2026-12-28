# Of l2s.sl, the compiler, which imports this file in its place: the lints.

# ---- Lints ------------------------------------------------------------------
#
# Off by default (-W NAME, -W all, --lint): the definitions of the program's
# own files (not the stdlib's) are checked by their ops (LogOp), logged while
# they compile.  The table of definitions (lw-rec) holds a Def of each
# dictionary entry.

[*] -> [* | p:ptr:rax]
inline :asm lint-on { lea rax, [rel l2s_vars + 0xa60] } ;      # the lints on, a bit each (lint-bit)
[*] -> [* | p:ptr:rax]
inline :asm opt-werror { lea rax, [rel l2s_vars + 0xa68] } ;   # --Werror
[*] -> [* | p:ptr:rax]
inline :asm lg-n { lea rax, [rel l2s_vars + 0xa70] } ;         # the log's bytes
[*] -> [* | p:ptr:rax]
inline :asm lg-mute { lea rax, [rel l2s_vars + 0xa78] } ;      # > 0: a body copied (a const's, an inline word's)
[*] -> [* | p:ptr:rax]
inline :asm lg-on { lea rax, [rel l2s_vars + 0xa80] } ;        # a definition of the program's is logged
[*] -> [* | p:ptr:rax]
inline :asm fx-ok { lea rax, [rel l2s_vars + 0xa88] } ;        # an effect was read (fx-read): the outputs'
[*] -> [* | p:ptr:rax]
inline :asm fx-out { lea rax, [rel l2s_vars + 0xa90] } ;       # count (-1: varying), the tags of the inputs' top
[*] -> [* | p:ptr:rax]
inline :asm fx-in { lea rax, [rel l2s_vars + 0xbe0] } ;        # (the inputs' count)
[*] -> [* | p:ptr:rax]
inline :asm fx-ina { lea rax, [rel l2s_vars + 0xa98] } ;       # and of the outputs' (address, length; 0 0: none)
[*] -> [* | p:ptr:rax]
inline :asm fx-inn { lea rax, [rel l2s_vars + 0xaa0] } ;
[*] -> [* | p:ptr:rax]
inline :asm fx-outa { lea rax, [rel l2s_vars + 0xaa8] } ;
[*] -> [* | p:ptr:rax]
inline :asm fx-outn { lea rax, [rel l2s_vars + 0xab0] } ;
# The built-in syscall's entry.
[*] -> [* | p:ptr:rax]
inline :asm syscall-entry { lea rax, [rel l2s_vars + 0x4000] } ;
[*] -> [* | p:ptr:rax]
inline :asm warn-redef { lea rax, [rel l2s_vars + 0xab8] } ;   # -W redefine (-W all, --lint)
[*] -> [* | p:ptr:rax]
inline :asm nedges { lea rax, [rel l2s_vars + 0xac0] } ;       # the imports (edges)
[*] -> [* | p:ptr:rax]
inline :asm lw-tab { mov rax, [rel l2s_vars + 0x3330] } ;
[*] -> [* | p:ptr:rax]
inline :asm own-c { mov rax, [rel l2s_vars + 0x32d0] } ;        # of each file: 0 not known, 1 the stdlib's, 2 the program's
[*] -> [* | p:ptr:rax]
inline :asm edges { mov rax, [rel l2s_vars + 0x32d8] } ;        # (ImportEdge)
[*] -> [* | p:ptr:rax]
inline :asm lg-buf { mov rax, [rel l2s_vars + 0x32a8] } ;      # (a mapping of its own, lg-log-init: the match guards' ops in the
         # first 8 MiB, lg-guards, then the definitions'; its slot's 256 MiB
         # in the region when that cannot be mapped)
[*] -> [* | p:ptr:rax]
inline :asm lg-buf-cell { lea rax, [rel l2s_vars + 0x32a8] } ;
# (the guard page at the end of the log's own mapping: 0 without one)
[*] -> [* | p:ptr:rax]
inline :asm lg-guard-page { lea rax, [rel l2s_vars + 0x45b8] } ;
[*] -> [* | p:ptr:rax]
inline :asm lg-pend { mov rax, [rel l2s_vars + 0x3310] } ;      # labels not logged: the next one logged is theirs
[*] -> [* | p:ptr:rax]
inline :asm lg-npend { lea rax, [rel l2s_vars + 0xb68] } ;
[*] -> [* | p:ptr:rax]
inline :asm lg-start { lea rax, [rel l2s_vars + 0xb70] } ;     # where the definition's ops begin
[*] -> [* | p:ptr:rax]
inline :asm lg-fo { lea rax, [rel l2s_vars + 0xb78] } ;        # the innermost loop's end when it is a for (else -1),
[*] -> [* | p:ptr:rax]
inline :asm lg-fb { lea rax, [rel l2s_vars + 0xb80] } ;        # and whether a break and a continue went to it
[*] -> [* | p:ptr:rax]
inline :asm lg-fc { lea rax, [rel l2s_vars + 0xb88] } ;
[*] -> [* | p:ptr:rax]
inline :asm lg-gn { lea rax, [rel l2s_vars + 0xbe8] } ;        # the guards' ops: from 24 MiB into the log
# (set once an op did not fit in the log: a definition whose ops are
# not all there is no logged one, and the stack effect check reads its
# comment, as of one not logged)
[*] -> [* | p:ptr:rax]
inline :asm lg-full { lea rax, [rel l2s_vars + 0x45a8] } ;
# (the refs a definition had when it first used a compile-only word: the
# ones before it stay when the definition becomes compile-only: the program
# meets them first)
[*] -> [* | p:ptr:rax]
inline :asm taint-nrefs { lea rax, [rel l2s_vars + 0x45b0] } ;
# (the record of the immediate word running (see emit-rec): the inputs
# pushed while it runs, the text it emits, have it)
[*] -> [* | p:ptr:rax]
inline :asm emit-src { lea rax, [rel l2s_vars + 0x46f8] } ;
# (the record of the immediate word that emitted the first compile-only
# word a definition used, 0: none)
[*] -> [* | p:ptr:rax]
inline :asm taint-via { lea rax, [rel l2s_vars + 0x46f0] } ;
# (-W no-implicit-compile-only given: the warning, on by default, off)
[*] -> [* | p:ptr:rax]
inline :asm ico-off { lea rax, [rel l2s_vars + 0x46e8] } ;
[*] -> [* | p:ptr:rax]
inline :asm lg-lim { lea rax, [rel l2s_vars + 0xbf0] } ;       # where the ops being logged must end
[*] -> [* | p:ptr:rax]
inline :asm lg-mt { mov rax, [rel l2s_vars + 0x3308] } ;        # matches: the cells tested, the first and last
[*] -> [* | p:ptr:rax]
inline :asm lg-mtn { lea rax, [rel l2s_vars + 0xbf8] } ;       # guard (each: the next, its ops' start and end)

# The bit of a lint of l2s's own (0: it is none).
[*, addr:ptr | n:int] -> [* | bit:int]
word lint-bit
    let a n in
        a n "must-use" s= if 256 ret end
        a n "null-read" s= if 512 ret end
        0
    end
end

# A warning that is no lint.
[*, addr:ptr | n:int] -> [* | bool]
word warn-name?
    let a n in
        a n "implicit-compile-only" s= a n "kinds" s= or a n "typed-effects" s= or a n "redefine" s= or a n "skipped-else" s= or
        a n "effect-missing" s= or a n "bare-types" s= or
        a n "local-hides-word" s= or
        a n "memory" s= or a n "memory=all" s= or a n "memory=marks" s= or a n "maybe" s= or a n "maybe=all" s= or a n "maybe=count" s= or
    end
end

global warn-groups  # the names -W gave: 1 on, 0 off (a smap; "all": those not named)

# -W's NAME or no-NAME, for the warnings of libraries.
[*, addr:ptr, n:int | on:bool] -> [*]
word warn-group-set
    let a n on in
        a n "typed-effects" s= if "kinds" n! a! end
        # (all: those named before too)
        warn-groups @ 0 == a n "all" s= or if 8 smap_new warn-groups! end
        warn-groups @ a n on smap_set drop
    end
end

# A library's warning is off: -W no-CODE, else no-GROUP (group-n 0: it has
# none), else no-all.
[*, code:ptr, code-n:int, group:ptr | group-n:int] -> [* | bool]
word warn-off?
    warn-groups @ 0 == if 2drop 2drop 0 ret end
    let a n ga gn in
        warn-groups @ a n smap_find not if
            drop warn-groups @ ga gn smap_find not if
                drop warn-groups @ "all" smap_find not if drop 1 end
            end
        end
        0 ==
    end
end

# -W NAME (-W no-NAME turns it off).
[*, addr:ptr | n:int] -> [*]
word warn-option
    let a n in
        n 3 > and-if a 3 "no-" s= end if
            a 3 + n 3 - 0 warn-group-set
            a 3 + n 3 - warn-option-off ret
        end
        a n 1 warn-group-set
        a n "implicit-compile-only" s= if ico-off 0 ! ret end
        a n "effect-missing" s= if 1 ef-miss! end
        # (each `ptr` too only when it is named)
        a n "bare-types" s= if 1 ef-bare! end
        a n "kinds" s= a n "typed-effects" s= or a n "all" s= or if kd-off 0 ! end
        a n "redefine" s= a n "all" s= or if warn-redef 1 ! end
        # (memory: what is never freed only when it is named)
        a n "memory" s= if mz-on @ 1 bor mz-on! end
        a n "memory=all" s= if mz-on @ 3 bor mz-on! end
        a n "memory=marks" s= if mz-on @ 4 bor mz-on! end
        a n "maybe" s= if mz-on @ 8 bor mz-on! may-on @ 1 bor may-on! end
        a n "maybe=all" s= if mz-on @ 8 bor mz-on! may-on @ 3 bor may-on! end
        a n "maybe=count" s= if mz-on @ 8 bor mz-on! may-on @ 7 bor may-on! end
        a n "all" s= if
            lint-on 1023 ! lint-ask-all
        elif a n lint-bit if
            lint-on lint-on @ a n lint-bit bor !
        elif a n warn-name? not if
            a n lint-ask
        end
    end
end

# -W no-NAME: the warning or lint off (no-all: every one).
[*, addr:ptr | n:int] -> [*]
word warn-option-off
    let a n in
        a n "implicit-compile-only" s= a n "all" s= or if ico-off 1 ! end
        a n "effect-missing" s= a n "all" s= or if 2 ef-miss! end
        a n "bare-types" s= a n "all" s= or if 0 ef-bare! end
        a n "kinds" s= a n "typed-effects" s= or a n "all" s= or if kd-off 1 ! end
        a n "redefine" s= a n "all" s= or if warn-redef 0 ! end
        a n "memory" s= a n "all" s= or if mz-on @ 8 band mz-on! end
        a n "maybe" s= a n "all" s= or if mz-on @ 23 band mz-on! 0 may-on! end
        a n "all" s= if
            lint-on 0 ! lint-want 0 !
        else
            lint-on lint-on @ a n lint-bit -1 bxor band !
            a n lint-drop
        end
    end
end

# Its number in the dictionary.
[* | entry:Entry] -> [* | i:int]
inline word entry-no dict - Entry.size / end

# Its record in the table of definitions.
[* | entry:Entry] -> [* | rec:Def]
word lw-rec entry-no Def.size * lw-tab + end

# An op logged.
[*, kind:int, a:int, n:int, line:int | column:int] -> [*]
word lg-at
    let k a n l c in
        lg-on @ lg-mute @ 0 == and lg-n @ lg-lim @ >= and if lg-full 1 ! end
        lg-on @ lg-mute @ 0 == and lg-n @ lg-lim @ < and if
            # (the op's text, when its record lacks it: --preview and
            # ct-definition-body read it)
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

# A label not logged (an elif chain's if's end, the chain's):
# the ops going to it go to the next label logged.
[* | label:int] -> [*]
word lg-skip
    lg-on @ lg-mute @ 0 == and if
        lg-npend @ 8 * lg-pend + swap !
        lg-npend lg-npend @ 1 + !
    else
        drop
    end
end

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

# An if's end label placed.  The ifs of an elif chain end at its first
# one's end label.
[*, label:int | merged:int] -> [*]
word lg-if-end
    let l m in
        m and-if
            last-merged @ or-if peek-token "end" s= end
        end
        if l lg-skip else m if l pv-chain-name end 6 l lg-lab end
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
            -1 2 0 block-body 6 expect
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

# The absolute path is below a stdlib/ with stdlib.sl in it.
[*, addr:ptr | n:int] -> [* | bool]
word l2-stdlib?
    let a n in
        a n "/stdlib/" has-text? not if 0 ret end
        # (the one of the install, else a copy)
        1 incs entry dup Text.at@ swap Text.len@
        let r rn in n rn > and-if a rn r rn s= end end
        if 1 ret end
        0
        while dup 8 + n <= do
            dup a + 8 "/stdlib/" s= if
                pool-free @
                let i c in
                    a i 8 + pool-append "stdlib.sl" pool-append 0 pool-byte
                    c 0 syscall.access 0 ==
                    pool-free c !
                    if 1 ret end
                    i
                end
            end
            1 +
        end
        drop 0
    end
end

# One of the program's own (not in l2's stdlib: a directory of that name with
# stdlib.sl in it).
[* | file:File] -> [* | bool]
word own-file?
    let f:File in
        f 0 == if 0 ret end
        # (what is typed at the prompt is the program's own)
        f.path@ u8@ '<' == if opt-repl @ 0 != ret end
        f files - File.size / own-c +
        let oc in
            oc u8@ if oc u8@ 2 == ret end
            f file-abs-path str-text l2-stdlib? if 1 else 2 end
            oc over u8!
            2 ==
        end
    end
end

# Its warnings are not told: one of the stdlib/ and libs/ of the install, for a
# program that is not below the install itself (in l2's repository all are told).
[* | file:File|0] -> [* | bool]
word quiet-file?
    let f:File in
        f 0 == if 0 ret end
        0 incs entry dup Text.at@ swap Text.len@ f file-abs-path str-text
        let r rn p n in
            rn 0 == n rn <= or if 0 ret end
            p rn r rn s= not if 0 ret end
            p rn + n rn - "stdlib/" starts? p rn + n rn - "libs/" starts? or not if 0 ret end
            input-file file-abs-path str-text
            let mp mn in
                mn rn > if mp rn r rn s= not else 1 end
            end
        end
    end
end

# The last definition is another file's (an import's): a suffix
# modifier is not its.  (Not in the new bodies compile-time code gave: each
# definition there has its own modifiers after it.)
[*] -> [* | bool]
word last-def-elsewhere?
    bd-read-e @ if tok @ bd-read-a @ >= tok @ bd-read-e @ <= and if 0 ret end end
    last-def @ dup 0 == if ret end
    lw-rec Def.file@
    dup file @ == if drop 0 ret end
    # (at the prompt: the definition typed before this line)
    dup 0 != file @ 0 != and if
        dup dup File.path@ swap File.path_len@ "<repl>" s=
        file @ dup File.path@ swap File.path_len@ "<repl>" s= and if drop 0 ret end
    end
    # (both of what an imported library's code put in the input: the file they
    # were written in)
    tok @ addr-place drop !=
end

# The definition's place in the table: the keyword before its
# name (the token) and its file.
[* | entry:Entry] -> [*]
word lw-note
    lw-rec
    let r:Def in
        0 r.at! file @ r.file! 0 r.logged! 0 r.intext! 0 r.shown!
        ef-pend @ r.effect! 0 ef-pend!
        file @ if
            tok @ file @ File.start@ > tok @ file @ File.end@ < and
            let intext in
                # (the keyword: the token before the name, in a text the
                # compiler made too, up to a NUL)
                tok @ tok-line @ intext if file @ File.start@ else tok @ 256 - end
                let p l st in
                    while p st > and-if p 1 - u8@ dup c-space? swap 0 != and end do
                        -1 p+! p u8@ '\n' == if -1 l+! end
                    end
                    while p st > and-if p 1 - u8@ dup c-space? not swap 0 != and end do -1 p+! end
                    p r.at!
                    intext if
                        l r.line! 1 r.intext! p r.shown!
                    elif sbo-decl dup if
                        # (a body set: its declaration's, for its comment)
                        dup addr-file
                        let d f in
                            f if
                                d r.at! f r.file! f d file-line-of r.line! 1 r.intext! d r.shown!
                            end
                        end
                    elif drop gen-at GenAt.at@ and-if tok @ gen-at GenAt.start@ >= tok @ gen-at GenAt.end@ < and end if
                        gen-at GenAt.file@ r.file! gen-at GenAt.line@ r.line! gen-at GenAt.at@ r.shown!
                        r pm-note-made
                    else
                        # (text compile-time code emitted: where its keyword's
                        # text came from)
                        p addr-place
                        let pf pa in
                            pf if
                                pf r.file! pf pa file-line-of r.line! pa r.shown!
                            end
                        end
                        r pm-note-made
                    end
                end
            end
        else
            r pm-note-made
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

# The side of an effect ([...]) counted: -1 varying (a ...),
# else its items (separated by , or |, other than *), one of a kind of
# more cells (s:str) counted as those.
[*, addr:ptr | n:int] -> [* | count:int]
word fx-count
    let a n in
        0
        let i in
            while i 2 + n < do
                a i + u8@ '.' == and-if a i + 3 "..." s= end if -1 ret end
                1 i+!
            end
        end
        0 0
        let k st in
            0
            let i in
                while i n <= do
                    i n == or-if a i + u8@ is? [',' | '|'] end if
                        a st + i st - fx-trim
                        let ta tn in
                            tn 0 > and-if tn 1 == and-if ta u8@ '*' == end not end if
                                ta tn kd-item-cells k+!
                            end
                        end
                        i 1 + st!
                    end
                    1 i+!
                end
            end
            k
        end
    end
end

# Without the white space around it.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word fx-trim
    let a n in
        while n 0 > and-if a u8@ c-space? end do 1 a+! -1 n+! end
        while n 0 > and-if a n + 1 - u8@ c-space? end do -1 n+! end
        a n
    end
end

# An item without its mark: `own NAME` (the word that calls has to free it, or gives
# it away), `tmp NAME` (a later call overwrites it).  An item that is only named so
# has none.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word fx-bare
    let a n in
        n 4 > if a 4 "own " s= a 4 "tmp " s= or if 4 a+! -4 n+! end end
        a n fx-trim
    end
end

global fx-txa       # the text of the effect fx-read found
global fx-txn

# The outputs, with the alternatives after the effect (`|| [...]`, from
# at on): -1 (varying) when one leaves another number of values.
[*, addr:ptr, n:int, at:int | out:int] -> [* | out:int]
word fx-alts
    let a n r out in
        1 0
        let go e in
            while go do
                0 go!
                while r n < and-if a r + u8@ c-space? end do 1 r+! end
                n r - 2 >= and-if a r + 2 "||" s= end if
                    2 r+!
                    while r n < and-if a r + u8@ c-space? end do 1 r+! end
                    r n < and-if a r + u8@ '[' == end if
                        r 1 + e!
                        while e n < and-if a e + u8@ ']' != end do 1 e+! end
                        e n < if
                            a r + 1 + e r - 1 - fx-count out != if -1 out! end
                            e 1 + r!
                            1 go!
                        end
                    end
                end
            end
        end
        out
    end
end

# Past the `|| [...]` alternatives from at on.
[*, addr:ptr, n:int | at:int] -> [* | at:int]
word fx-alts-end
    let a n r in
        begin
            r
            let q in
                while q n < and-if a q + u8@ c-space? end do 1 q+! end
                n q - 2 >= and-if a q + 2 "||" s= end not if r ret end
                2 q+!
                while q n < and-if a q + u8@ c-space? end do 1 q+! end
                q n < and-if a q + u8@ '[' == end not if r ret end
                q 1 +
                let e in
                    while e n < and-if a e + u8@ ']' != end do 1 e+! end
                    e n >= if r ret end
                    e 1 + r!
                end
            end
        again
    end
end

# The name of a side's top item, without its :type ([* | n:int] gives n;
# 0 0: none).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word fx-topname
    let a n in
        0 0 0
        let ta tn st in
            0
            let i in
                while i n <= do
                    i n == or-if a i + u8@ is? [',' | '|'] end if
                        a st + i st - fx-trim
                        let xa xn in
                            xn 0 > and-if xn 1 == and-if xa u8@ '*' == end not end if
                                xa ta! xn tn!
                            end
                        end
                        i 1 + st!
                    end
                    1 i+!
                end
            end
            tn 0 == if 0 0 ret end
            0
            let i in
                while i tn < and-if ta i + u8@ ':' != end do 1 i+! end
                ta i fx-trim fx-bare
            end
        end
    end
end

# It has a `...`.
[*, addr:ptr | n:int] -> [* | bool]
word fx-dots?
    let a n in
        0
        let i in
            while i 2 + n < do
                a i + u8@ '.' == and-if a i + 3 "..." s= end if 1 ret end
                1 i+!
            end
        end
        0
    end
end

# A side counted by the data stack's top input ([*, n ... | x], n that
# input's name, in fx-tna): its items other than `n ...`, else -1.
[*, addr:ptr | n:int] -> [* | fixed:any]
word fx-byname
    let a n in
        0 0 0 0
        let k c st bad in
            0
            let i in
                while i n <= do
                    i n == or-if a i + u8@ is? [',' | '|'] end if
                        a st + i st - fx-trim
                        let xa xn in
                            xn 0 > and-if xn 1 == and-if xa u8@ '*' == end not end if
                                xn 3 >= and-if xa xn + 3 - 3 "..." s= end if
                                    xa xn 3 - fx-trim
                                    let ya yn in
                                        yn 0 > yn fx-tnn @ == and and-if ya yn fx-tna @ fx-tnn @ s= end if
                                            1 c+!
                                        else
                                            1 bad!
                                        end
                                    end
                                else
                                    xa xn fx-dots? if 1 bad! else 1 k+! end
                                end
                            end
                        end
                        i 1 + st!
                    end
                    1 i+!
                end
            end
            bad c 1 != or if -1 else k end
        end
    end
end

# The return stack's effect, `R: [ins] -> [outs]` (with `|| [outs]`
# alternatives), from at on: fx-rok and the rest set when there is one.
[*, addr:ptr, n:int | at:int] -> [*]
word fx-rclause
    let a n r in
        while r n < and-if a r + u8@ c-space? end do 1 r+! end
        n r - 2 >= and-if a r + 2 "R:" s= end not if ret end
        2 r+!
        while r n < and-if a r + u8@ c-space? end do 1 r+! end
        # (`R: ?`: not known, and the paths of its callers not checked past
        # a call of it)
        r n < and-if a r + u8@ '?' == end if
            fx-rok 1 ! fx-rkn 0 ! fx-rin 0 ! fx-rout 0 ! fx-rq 1 !
            ret
        end
        r n < and-if a r + u8@ '[' == end not if ret end
        r 1 +
        let j in
            while j n < and-if a j + u8@ ']' != end do 1 j+! end
            j n >= if ret end
            j 1 +
            let q in
                while q n < and-if a q + u8@ c-space? end do 1 q+! end
                n q - 2 >= and-if a q + 2 "->" s= end not if ret end
                2 q+!
                while q n < and-if a q + u8@ c-space? end do 1 q+! end
                q n < and-if a q + u8@ '[' == end not if ret end
                q 1 +
                let k in
                    while k n < and-if a k + u8@ ']' != end do 1 k+! end
                    k n >= if ret end
                    a r + 1 + j r - 1 - fx-count
                    a q + 1 + k q - 1 - fx-count
                    let ri ro in
                        a n k 1 + ro fx-alts ro!
                        fx-rok 1 !
                        fx-rkn ri 0 >= ro 0 >= and !
                        fx-rin ri 0 max !
                        fx-rout ro 0 max !
                        ri 0 < ro 0 < and if
                            a r + 1 + j r - 1 - fx-byname
                            a q + 1 + k q - 1 - fx-byname
                            let bi bo in
                                bi 0 >= bo 0 >= and if fx-rbt 1 ! fx-rin bi ! fx-rout bo ! end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The line's comment (after its first #) documents an effect, the
# inputs and outputs in brackets, an arrow between them
# (fx-ok and the rest set).
[*, addr:ptr | n:int] -> [* | bool]
word fx-line
    let a n in
        0
        let i in
            while i n < and-if a i + u8@ '#' != end do 1 i+! end
            i n == if 0 ret end
            a n i 1 + fx-line-from
        end
    end
end

# The effect in the text from i on (fx-line's, after the comment's #; an
# :asm word's declaration of its operands).
[*, addr:ptr, n:int | i:int] -> [* | bool]
word fx-line-from
    let a n i in
            while i n < do
                a i + u8@ '[' == if
                    i 1 +
                    let j in
                        while j n < and-if a j + u8@ ']' != end do 1 j+! end
                        j n == if 0 ret end
                        j 1 +
                        let q in
                            while q n < and-if a q + u8@ c-space? end do 1 q+! end
                            n q - 2 >= and-if a q + 2 "->" s= end if
                                2 q+!
                                while q n < and-if a q + u8@ c-space? end do 1 q+! end
                                q n < and-if a q + u8@ '[' == end if
                                    q 1 +
                                    let k in
                                        while k n < and-if a k + u8@ ']' != end do 1 k+! end
                                        k n < if
                                            fx-ok 1 ! fx-txa a i + ! fx-txn k 1 + i - !
                                            a i + 1 + j i - 1 - fx-count fx-in swap !
                                            a q + 1 + k q - 1 - fx-count fx-out swap !
                                            a n k 1 + fx-out @ fx-alts fx-out swap !
                                            a i + 1 + j i - 1 - fx-topname fx-tnn swap ! fx-tna swap !
                                            a n a n k 1 + fx-alts-end fx-rclause
                                            fx-ina a i + 1 + ! fx-inn j i - 1 - !
                                            fx-outa a q + 1 + ! fx-outn k q - 1 - !
                                            1 ret
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                1 i+!
            end
            0
    end
end

# A line of definition modifiers (inline, preserve,
# runtime, priority N), which may sit between a comment and its definition.
[*, addr:ptr | n:int] -> [* | bool]
word fx-modifiers?
    md-n @ if over over md-line? if 2drop 1 ret end end
    let a n in
        0 0
        let i items in
            while i n < and-if a i + u8@ c-space? end do 1 i+! end
            while i n < do
                0
                let m in
                    n i - 6 >= and-if a i + 6 "inline" s= end if 6 i+! 1 m! end
                    m not if n i - 8 >= and-if a i + 8 "preserve" s= end if 8 i+! 1 m! end end
                    m not if n i - 7 >= and-if a i + 7 "runtime" s= end if 7 i+! 1 m! end end
                    m not if n i - 8 >= and-if a i + 8 "priority" s= end if
                        i 8 +
                        let j in
                            j n >= if 0 ret end
                            a j + u8@ c-space? not if 0 ret end
                            while j n < and-if a j + u8@ c-space? end do 1 j+! end
                            j n < and-if a j + u8@ '-' == end if 1 j+! end
                            j n >= if 0 ret end
                            a j + u8@ digit-value 10 < not if 0 ret end
                            while j n < and-if a j + u8@ digit-value 10 < end do 1 j+! end
                            j i! 1 m!
                        end
                    end end
                    m not if 0 ret end
                    1 items+!
                    while i n < and-if a i + u8@ c-space? end do 1 i+! end
                end
            end
            items 0 >
        end
    end
end

# Where a comment starts on a definition's own line, from its keyword on:
# the first '#' outside a string or character literal (as the lexer reads
# them: to the next unescaped quote), else end (a literal still open at
# the line's end, or none).
[*, from:ptr | end:ptr] -> [* | at:ptr]
word fx-line-comment
    let p e in
        while p e < do
            p u8@
            let c in
                c '#' == if p ret end
                c is? ['"' | '\''] if
                    1 p+!
                    while p e < and-if p u8@ c != end do
                        p u8@ '\\' == p 1 + e < and if 1 p+! end
                        1 p+!
                    end
                    p e >= if e ret end
                end
            end
            1 p+!
        end
        e
    end
end

const FX_MEMO 8192
global fx-of            # the definition whose paths are followed (0: none)
global fx-memo          # the records (0: none kept, as for libl2, whose texts come and go)

[* | entry:Entry] -> [* | rec:FxMemo]
inline word fx-memo-rec entry-no FX_MEMO 1 - band FxMemo.size * fx-memo @ + end

[* | entry:Entry] -> [*, keyword:ptr, file:File, place:int, name:ptr, operands:ptr, kinds:any, modifiers:any | units:any]
word fx-memo-key
    let e:Entry in
        e lw-rec let r:Def in r.at@ r.file@ r.intext@ end
        e.name@
        e ad-rec dup if AsmDecl.decl@ end
        kd-n @ md-n @ ns-nunits @
    end
end

# The definition is made anew.
[* | entry:Entry] -> [*]
word fx-forget
    fx-memo @ if fx-memo-rec 0 FxMemo.entry! else drop end
end

# The cells fx-read sets, kept and put back.
[* | rec:FxMemo] -> [*]
word fx-save
    let m:FxMemo in
        fx-ok @ m.ok! fx-in @ m.in! fx-out @ m.out!
        fx-ina @ m.ina! fx-inn @ m.inn! fx-outa @ m.outa! fx-outn @ m.outn!
        fx-rok @ m.rok! fx-rkn @ m.rkn! fx-rin @ m.rin! fx-rout @ m.rout!
        fx-rbt @ m.rbt! fx-rq @ m.rq!
        fx-tna @ m.tna! fx-tnn @ m.tnn! fx-txa @ m.txa! fx-txn @ m.txn!
    end
end

[* | rec:FxMemo] -> [*]
word fx-load
    let m:FxMemo in
        fx-ok m.ok@ ! fx-in m.in@ ! fx-out m.out@ !
        fx-ina m.ina@ ! fx-inn m.inn@ ! fx-outa m.outa@ ! fx-outn m.outn@ !
        fx-rok m.rok@ ! fx-rkn m.rkn@ ! fx-rin m.rin@ ! fx-rout m.rout@ !
        fx-rbt m.rbt@ ! fx-rq m.rq@ !
        fx-tna m.tna@ ! fx-tnn m.tnn@ ! fx-txa m.txa@ ! fx-txn m.txn@ !
    end
end

# The effect of the definition (fx-read-anew), kept for the next time.
[* | entry:Entry] -> [*]
word fx-read
    dup lw-rec Def.effect@ ef-ready
    dup if Effect.same@ end
    dup if
        over ad-rec ks-n @ bor if drop else
            EffectText.cells@ fx-load lw-rec Def.file@ kd-file! ret
        end
    else drop end
    fx-memo @ 0 == if fx-read-anew ret end
    dup fx-memo-key 8 pick fx-memo-rec
    let e k f p n d kn mn un m:FxMemo in
        m.entry@ e == if
            m.at@ k == m.file@ f == and m.intext@ p == and m.name@ n == and
            m.decl@ d == and m.nkinds@ kn == and m.nmods@ mn == and m.nunits@ un == and if
                m fx-load
                kd-file m.kfile@ !
                ret
            end
        end
        e fx-read-anew
        e m.entry! k m.at! f m.file! p m.intext! n m.name! d m.decl! kn m.nkinds! mn m.nmods! un m.nunits!
        m fx-save
        kd-file @ m.kfile!
    end
end

# The effect of the definition, on the line above it (fx-ok 0: none).
# An :asm word that declares its operands has the declaration's (its
# registers no :type), its return stack's effect the one above it unless the
# declaration has one.
[* | entry:Entry] -> [*]
word fx-read-anew
    ks-n @ if dup ks-read if drop ret end end
    dup lw-rec Def.effect@ if dup ef-read else fx-clear end
    ad-rec dup 0 == if drop ret end
    AsmDecl.decl@ str-text
    let a n in
        a n "R:" has-text? if
            fx-clear
            a n 0 fx-line-from drop
        else
            fx-rok @ fx-rkn @ fx-rin @ fx-rout @ fx-rbt @ fx-rq @
            fx-clear
            a n 0 fx-line-from drop
            fx-rq swap ! fx-rbt swap ! fx-rout swap ! fx-rin swap ! fx-rkn swap ! fx-rok swap !
        end
    end
    fx-ina 0 ! fx-inn 0 ! fx-outa 0 ! fx-outn 0 !
end

# No effect read.
[*] -> [*]
word fx-clear
    fx-ok 0 ! fx-in 0 ! fx-out 0 ! fx-ina 0 ! fx-inn 0 ! fx-outa 0 ! fx-outn 0 !
    fx-rok 0 ! fx-rkn 0 ! fx-rin 0 ! fx-rout 0 ! fx-rbt 0 ! fx-rq 0 !
end

# An effect in the old place, a comment above the word or on its line. It is not
# read; the warning about the missing effect says how it gets above the word.
[* | rec:Def] -> [* | bool]
word fx-old?
    let r:Def in
        r.at@ 0 == r.intext@ 0 == or if 0 ret end
        r.file@ File.start@ r.at@ dup
        let st kw ls in
            kw
            let le in
                while le u8@ '\n' != and-if le u8@ 0 != end do 1 le+! end
                kw le fx-line-comment le over - fx-line if 1 ret end
            end
            while ls st > and-if ls 1 - u8@ '\n' != end do -1 ls+! end
            while ls st > do
                ls 1 - dup
                let pe ps in
                    while ps st > and-if ps 1 - u8@ '\n' != end do -1 ps+! end
                    ps pe trim-span over -
                    let a n in
                        n 0 > and-if a u8@ '#' == end if a n fx-line if 1 ret end
                        elif a n fx-modifiers? not if 0 ret end
                    end
                    ps ls!
                end
            end
            0
        end
    end
end

# The column of a definition's keyword (1 when not known).
[* | rec:Def] -> [* | column:int]
word lw-col
    Def.shown@ dup if col-of else drop 1 end
end

# A lint's report (an error with --Werror).
[*, name-addr:ptr, name-n:int, message-addr:ptr, message-n:int, file:File|0, line:int, column:int | length:int] -> [*]
word lint-report
    3 pick quiet-file? if 2drop 2drop 2drop 2drop ret end
    lint-held @ if lint-hold ret end
    let na nn ma mn f l c n in
        ct-tb-n @
        let s in
            na nn "effect-wrong" s= not if "warning-" tb-append end na nn tb-append
            s tb-take str-text
        end
        ma mn
        f file-abs-path str-text
        let ca cn ma2 mn2 pa pn in
            opt-werror @ if "error" else "warning" end ca cn ma2 mn2 pa pn l c n 1 max dg-render
        end
        opt-werror @ if dg-errs dg-errs @ 1 + ! else dg-warns dg-warns @ 1 + ! end
    end
end

# A lint's report at an op (ct-tb from s on
# holds the message).
[*, name-addr:ptr, name-n:int, op:LogOp | length:int] -> [*]
word lint-at-op
    let na nn o:LogOp n in
        na nn lint-s @ tb-take str-text o.file@ o.line@ o.col@ n lint-report
    end
end

[*] -> [* | p:ptr:rax]
inline :asm lint-s { lea rax, [rel l2s_vars + 0xac8] } ;       # where the message being made starts in ct-tb

# The name of a compile-time built-in that does not return, one the
# compile-time reference documents as aborting or raising.
[*, addr:ptr | n:int] -> [* | bool]
word ct-noret-name?
    let a n in
        n 3 > if a 2 + u8@ '-' != else 1 end if 0 ret end
        a n "ct-parser-error" s= a n "ct-parser-error-at" s= or
        a n "ct-diagnostic-raise" s= or a n "ct-diagnostic-error" s= or
        a n "ct-diagnostic-error-at" s= or a n "ct-modifier-error" s= or
    end
end

# A word after which a path does not go on (one marked noreturn, a
# compile-time built-in that does not return).
[*, addr:ptr | n:int] -> [* | bool]
word exit-word? fx-noret? end

# Of its decimal form (a - counting).
[* | n:int] -> [* | digits:int]
word dec-len
    dup 0 < if 0 swap - dec-width 1 + else dec-width end
end
