# Of l2s.sl, the compiler, which imports this file in its place: definitions cloned and
# renamed, C functions at compile time.

import ../libs/l2cache.sl only cache_use_file cache_clean_sometimes

# ---- Cloning and renaming definitions ---------------------------------------

# A definition's handle's number.
[* | entry:Entry] -> [* | n:int]
word def-handle-id entry-no 1 + end

# A name for the entry's runtime label, from the end on.
[*, entry:Entry, addr:ptr | n:int] -> [*]
word add-alias
    let e a n in
        aliases nalias @ LabelAlias.[]
        dup a n ct-str LabelAlias.name!
        e LabelAlias.entry!
        nalias nalias @ 1 + !
    end
end

# The entry, unlinked from its name's chain.
[* | entry:Entry] -> [*]
word unlink-entry
    let e:Entry in
        e.name@ e.name_len@ bucket
        let b in
            b @ e == if
                b e.next@ ! ret
            end
            b @
            let p:Entry in
                while p 0 != do
                    p.next@ e == if
                        e.next@ p.next! ret
                    end
                    p.next@ p!
                end
            end
        end
    end
end

# The entry under a new name (at the head of its chain).
[*, entry:Entry, addr:ptr | n:int] -> [*]
word link-entry
    let e:Entry a n in
        e a n ct-str str-text drop Entry.name!
        n e.name_len!
        a n bucket
        let b in
            b @ e.next!
            b e !
        end
    end
end

# The definition's handle (nil: none).
[*, map:CtMap, key-addr:ptr, key-n:int | entry:Entry] -> [*]
word map-handle
    let m ka kn e in
        e if m ka kn 11 e map-sput else m ka kn 7 0 map-sput end
    end
end

# definition.selection.changed,
# when what the name selects changed.
[*, addr:ptr, n:int, prev:Entry, cur:Entry, cause-addr:ptr | cause-n:int] -> [*]
word sel-event
    let a n prev cur ca cn in
        prev cur == "definition.selection.changed" ev-wanted? not or if ret end
        map-make
        let pl in
            pl "name" 1 a n ct-str map-sput
            pl "previous-handle" prev map-handle
            pl "selected-handle" cur map-handle
            pl "cause" 1 ca cn ct-str map-sput
            "definition.selection.changed" pl ev-publish-own
        end
    end
end

# The places of the names of definitions cloned or renamed (their names
# new text; OldName)
[*] -> [* | p:ptr:rax]
inline :asm na-tab { lea rax, [rel l2s_vars + 0xfe8] } ;
[*] -> [* | p:ptr:rax]
inline :asm na-n { lea rax, [rel l2s_vars + 0xff0] } ;

# The definition's name is at addr in the source.
[*, entry:Entry | addr:ptr] -> [*]
word name-at-add
    let e a in
        na-tab @ 0 == if "na-tab" grow-table na-tab swap ! end
        na-tab @ na-n @ OldName.[]
        let q:OldName in e q.entry! a q.at! end
        na-n na-n @ 1 + !
    end
end

# Where the definition's name is in the source.
[* | entry:Entry] -> [* | addr:ptr]
word def-name-at
    na-n @
    let e:Entry i in
        while i 0 > do
            -1 i+!
            na-tab @ i OldName.[]
            let q:OldName in
                q.entry@ e == if q.at@ ret end
            end
        end
        e.name@
    end
end

# The text (nonempty, no spaces) is one token as the lexer reads it.
[*, addr:ptr | n:int] -> [* | bool]
word one-token?
    cur @ src-end @ lineno @
    let a n oc oe ol in
        cur a ! src-end a n + !
        peek '\\' == n 2 == and and-if a 1 + u8@ '`' == end if
            adv adv
        elif peek '`' == if
            adv
        else
            sep-len dup if
                for adv end
            else
                drop
                while more and-if word-char? end do adv end
                skip-brackets
            end
        end
        cur @ src-end @ ==
        cur oc ! src-end oe ! lineno ol !
    end
end

# (fails) the new name (op: 0 clone, 1 rename; flag: by handle) is not one
# a definition could declare.
[*, addr:ptr, n:int, bool | op:any] -> [*, addr:ptr | n:int]
word new-name-check
    let a n bn op in
        n 0 > and-if a u8@ dup '"' != swap '\'' != and end
        and-if
            1 0
            let ok i in
                while i n < do
                    a i + u8@ 32 <= if 0 ok! end
                    1 i+!
                end
                ok
            end
        end
        and-if a n one-token? end
        # (digits: an integer, of any size)
        and-if
            a u8@ is? ['+' | '-'] if 1 else 0 end
            dup n <
            let i some in
                while i n < do
                    a i + u8@ dup '0' < swap '9' > or if 0 some! end
                    1 i+!
                end
                some not
            end
        end
        and-if a n text-int nip not end
        # (a float has its point)
        and-if a n text-float nip not a n 0 '.' find-byte 0 < or end
        not if
            ct-tb-n @
            let s in
                "[definition-argument-invalid] ct-definition-" tb-append
                op if "rename" else "clone" end tb-append
                bn not if "-by-name" tb-append end
                ": '" tb-append a n tb-append "' is not a valid definition name" tb-append
                s tb-take str-text fail-tok
            end
        end
        a n
    end
end

# The eval library's (libl2s.sl): what gives a word whose code an earlier eval
# placed its new name, [*, old:any, old-n:any, new:any | new-n:any] -> [*]
global placed-renamed

# ct-definition-clone-by-name [*, name:any | new-name:any] -> [*, handle:any | found:any]
[* | bool] -> [*]
word b-clone
    dup >r
    "name" cpop-def-text r> 0 new-name-check rot cpop-target
    let na nn e:Entry in
        e 0 == if
            7 0 cpush 0 cpush-int ret
        end
        dict nwords @ Entry.[] na nn find-name
        let c pv in
            e c 128 copy-bytes
            # (its source its original's)
            c e ds-copy
            nwords nwords @ 1 + !
            c na nn link-entry
            c -1 Entry.label!
            c 0 Entry.seen!
            c 0 Entry.before!
            # (its place its original's)
            c e def-name-at name-at-add
            na nn reselect
            e.label@ 0 >= if
                e na nn add-alias
            elif e.label@ -2 == placed-renamed @ 0 != and if
                c -2 Entry.label!
                e.name@ e.name_len@ na nn placed-renamed @ call
            end
            # (its events)
            na nn find-name
            let cur in
                "definition.candidates.changed" ev-wanted? if
                    map-make
                    let pl in
                        pl "operation" 1 "clone" ct-str map-sput
                        pl "candidate" 11 c map-sput
                        pl "candidate-before" 7 0 map-sput
                        pl "candidate-after" 8 c def-record map-sput
                        pl "name" 1 na nn ct-str map-sput
                        pl "previous-selected" pv map-handle
                        pl "selected" cur map-handle
                        "definition.candidates.changed" pl ev-publish-own
                    end
                end
                na nn pv cur "clone" sel-event
            end
            11 c cpush 1 cpush-int
        end
    end
end

# A definition has a new name: so has its register entry (wr_NAME,
# ad-wr-emit) in the calls of it (ad-wr-split writes it into the code), for
# the next definition of the old name has a wr_NAME too.
[* | entry:Entry] -> [*]
word wr-rename
    dup ad-rec
    let e:Entry r:AsmDecl in
        r 0 == if ret end
        r.wrl@ 0 == if ret end
        # (its name mangled in the output, then taken back)
        on @ ct-tb-n @
        let o s in
            "call wr_" put e.name@ e.name_len@ put-mangled
            obuf @ o + on @ o - tb-append on o !
            s tb-take r.wrl!
        end
    end
end

# ct-definition-rename-by-name [*, name:any | new-name:any] -> [* | ok:bool] (flag: the
# definition by its handle).
[* | bool] -> [*]
word b-rename
    dup >r
    "name" cpop-def-text r> 1 new-name-check rot cpop-target
    let na nn e:Entry in
        e 0 == if
            0 cpush-int ret
        end
        # (one of the eval's own goes with it)
        e ct-held-entry
        e.name@ e.name_len@
        over over find-name na nn find-name
        "definition.candidates.changed" ev-wanted? if e def-record else 0 end
        # (its place the old name's still)
        e e def-name-at name-at-add
        # (and its source, which its new name is not in)
        e e ds-copy
        let oa on op np before in
            e unlink-entry
            e na nn link-entry
            oa on reselect
            na nn reselect
            e.label@ 0 >= if
                # (its label, renamed at the end, under the new name too)
                e.flags@ 64 bor e.flags!
                e wr-rename
                e na nn add-alias
            elif e.label@ -2 == placed-renamed @ 0 != and if
                # (its code is there from an earlier eval)
                oa on na nn placed-renamed @ call
            end
            # (its events)
            oa on find-name na nn find-name
            let os ns in
                before if
                    map-make
                    let pl in
                        pl "operation" 1 "rename" ct-str map-sput
                        pl "candidate" 11 e map-sput
                        pl "candidate-before" 8 before map-sput
                        pl "candidate-after" 8 e def-record map-sput
                        pl "old-name" 1 oa on ct-str map-sput
                        pl "new-name" 1 na nn ct-str map-sput
                        pl "old-previous-selected" op map-handle
                        pl "old-selected" os map-handle
                        pl "new-previous-selected" np map-handle
                        pl "new-selected" ns map-handle
                        "definition.candidates.changed" pl ev-publish-own
                    end
                end
                oa on op os "rename" sel-event
                na nn np ns "rename" sel-event
            end
        end
        1 cpush-int
    end
end

# The aliases' labels (NAME equ the entry's label), of the entries written.
[*] -> [*]
word put-aliases
    nalias @ for
        aliases nalias @ r@ - LabelAlias.[]
        dup LabelAlias.entry@ Entry.label@ 0 < if drop else
        let al:LabelAlias in
            al.name@ str-text put-name " equ " put
            obuf @ al.entry@ Entry.label@ +
            let p in
                while p u8@ ':' != do
                    p u8@ emit 1 p+!
                end
            end
            nl
        end
        end
    end
end

# A C function chosen over earlier words of its name, or whose
# address (&NAME) is taken: its label is written (see put-extern-labels).
[* | entry:Entry] -> [* | bool]
word extern-label?
    let e:Entry in
        e.kind@ 7 == e.seen@ 0 != and e.before@ 0 > e.flags@ 0x1000000 band or and
        and-if e.body@ as ExternSig ExternSig.variadic@ 0 == end
    end
end

# A C function chosen over earlier words of its name (a higher
# priority): the code that called them by their label calls the function
# (which has no label: C functions are called where they are used); not when
# no code kept names it (see drop-unused).
[*] -> [*]
word put-extern-labels
    nwords @ for
        dict nwords @ r@ - Entry.[]
        let e in
            e extern-label? if
                e dce-named? if
                    e Entry.name@ e Entry.name_len@ put-name ":" say
                    pushed -1 !
                    e put-extern-call
                    "    ret" say
                end
            end
        end
    end
end

# ---- ct-definition-predeclare-all -------------------------------------------

# ct-definition-predeclare-all met by the parser: run at once.
[*] -> [*]
word predeclare-now
    # (as compile-time code: an error in it ends the compile)
    ct-calls ct-calls @ 1 + !
    271 loc-add builtin-at
    ct-calls ct-calls @ 1 - !
end

[*] -> [* | p:ptr:rax]
inline :asm pd-names { lea rax, [rel l2s_vars + 0xa50] } ;     # the names ct-definition-predeclare-all registered (a map, 0: none)

# Each word the input defines from here on (the ones defined already
# too) defined now for compile-time code (its body compiled when it
# runs); its own definition, when the parser reaches it, takes its place.
[*] -> [*]
word b-predeclare
    flush-direct
    tok-count @ lex-state 0 0 0 0 0 0
    let tc c e l d mf t n tl dp el eld da dn pe in
        begin
            token
            tok-len @ 0 == if
                break
            end
            # (an :asm body's tokens are not L2's: `word [r12]` in it is
            # nasm's)
            ":asm" tok= if
                begin token tok-len @ 0 == "}" tok= or if break end again
                continue
            end
            "word" tok= if
                # (one inside a definition: that definition's `end` is
                # missing)
                dp 0 > if
                    c e l d mf t n tl
                    tok @ col-of tok-len @ tok-line @
                    let c2 e2 l2 d2 mf2 t2 n2 tl2 cc cl cln in
                        ct-tb-n @
                        let s in
                            "[parser-nested-definition] 'word' inside the definition of '" tb-append
                            da dn tb-append "': nested definitions are not supported; is an 'end' missing before it, to close '" tb-append
                            da dn tb-append "'?" tb-append
                            s tb-take
                        end
                        ct-tb-n @
                        let m s in
                            "while parsing definition '" tb-append da dn tb-append "'" tb-append
                            s tb-take str-text note+
                            c2 e2 l2 d2 mf2 t2 n2 tl2 lex-leave
                            tok-count tc !
                            dg-col cc ! dg-len cl ! dg-line cln !
                            # (that note before the compile-time stack's)
                            nt-pre nt-n @ !
                            m str-text fail
                        end
                    end
                end
                token
                tok-len @ 0 == if
                    break
                end
                tok @ da! tok-len @ dn! 1 dp! 0 eld!
                # (a name defined already is defined again: not one this
                # registered before, even when its own definition has come
                # since)
                pd-names @ 0 == if pd-names map-make ! end
                pd-names @ tok @ tok-len @ map-lookup nip nip not
                control-word? not and if
                    pd-names @ tok @ tok-len @ 0 1 map-sput
                    # (registered at its end: its own definition later not
                    # again, flag 0x100000)
                    add-word dup ct-record dup quiet-def
                    dup Entry.flags.addr dup @ 0x100000 bor !
                    pe!
                end
                continue
            end
            dp 0 > if
                # (blocks: an `if` on the line of an `else` of the block
                # open continues its chain)
                "if" tok= if
                    el -2 == dp eld == and
                    dup if 0 el! end
                    not if 1 dp+! end
                else
                    "while" tok= "for" tok= or "begin" tok= or "match" tok= or lang-block? or if
                        1 dp+!
                    end
                end
                "elif" tok= if -2 el! dp eld! end
                "end" tok= "again" tok= or "until" tok= or if
                    dp eld == if 0 eld! end
                    -1 dp+!
                    dp 0 == pe 0 != and if
                        pe publish 0 pe!
                    end
                end
            end
        again
        pe if pe publish end
        c e l d mf t n tl lex-leave
        tok-count tc !
    end
end

# ---- C functions at compile time --------------------------------------------
#
# l2s has no C library: a helper process linked with it (built by nasm and
# ld the first time) maps l2s's memory (a memfd, at the same addresses),
# finds a function with dlsym and runs the code l2s makes to call it, as a
# compiled program calls it.

# The helper, in assembly: memory mapped from fd 3, requests
# read from fd 4 (op, then three numbers; op 1: dlsym of the name at the
# first, op 2: the code at the first run with r12 and r13 the next two),
# replies (a number) written to fd 5; written by l2s itself (helper-elf),
# dlsym called through the slot at 0x400200.
[*] -> [*, addr:ptr | n:int]
word helper-text
    ct-tb-n @
    let s in
        "bits 64\ndefault rel\nglobal _start\nsection .bss\nbuf: resq 4\nsection .text\n_start:\n" tb-append
        "    and rsp, -16\n    mov edi, 4\n    lea rsi, [buf]\n    mov edx, 8\n    xor eax, eax\n    syscall\n    cmp rax, 8\n    jne .exit\n    mov rbx, [buf]\n    mov rdi, rbx\n    mov rsi, 0x34f800000\n    mov rdx, 3\n    mov r10, 0x100001\n    mov r8, 3\n    xor r9, r9\n    mov eax, 9\n    syscall\n    cmp rax, rbx\n    jne .exit\n    mov rdi, 0x34f800000\n    add rdi, rbx\n    mov rsi, 0x10000000\n    mov rdx, 7\n    mov r10, 0x100001\n    mov r8, 3\n    mov r9, 0x34f800000\n    mov eax, 9\n    syscall\n    mov rcx, 0x34f800000\n    add rcx, rbx\n    cmp rax, rcx\n    jne .exit\n    mov rdi, 0x35f800000\n    add rdi, rbx\n    mov rsi, 0x40000000\n    mov rdx, 3\n    mov r10, 0x100001\n    mov r8, 3\n    mov r9, 0x35f800000\n    mov eax, 9\n    syscall\n    mov rcx, 0x35f800000\n    add rcx, rbx\n    cmp rax, rcx\n    jne .exit\n    mov rdi, 0x39f800000\n    add rdi, rbx\n    mov rsi, 0x400000000\n    mov rdx, 3\n    mov r10, 0x100001\n    mov r8, 3\n    mov r9, 0x39f800000\n    mov eax, 9\n    syscall\n    mov rcx, 0x39f800000\n    add rcx, rbx\n    cmp rax, rcx\n    jne .exit\n    mov qword [buf], 1\n.reply:\n    mov rax, [buf]\n    mov [buf + 8], rax\n    mov qword [buf], 0\n    mov edi, 5\n    lea rsi, [buf]\n    mov edx, 16\n    mov eax, 1\n    syscall\n    mov edi, 4\n    lea rsi, [buf]\n    mov edx, 32\n    xor eax, eax\n    syscall\n    cmp rax, 32\n    jne .exit\n    cmp qword [buf], 1\n    je .sym\n    mov rcx, [buf + 8]\n    mov r12, [buf + 16]\n    mov r13, [buf + 24]\n    call rcx\n    mov [buf], r12\n    jmp .reply\n.sym:\n    xor edi, edi\n    mov rsi, [buf + 8]\n" tb-append
        "    mov rax, 0x400200\n    call [rax]\n" tb-append
        "    mov [buf], rax\n    jmp .reply\n.exit:\n    mov eax, 60\n    xor edi, edi\n    syscall\n" tb-append
        s tb-take str-text
    end
end

# n bytes read (all of them).
[*, fd:int, addr:ptr | n:int] -> [* | bool]
word read-full
    let fd a n in
        while n 0 > do
            fd a n syscall.read
            dup 0 <= if
                drop 0 ret
            end
            let got in
                got a+! n got - n!
            end
        end
        1
    end
end

# L2_CHECK_RSTACK asks for --check-rstack: its value trimmed, unless empty, 0,
# false or no (any case).
[*] -> [*]
word rstack-env
    "L2_CHECK_RSTACK" env-value dup 0 == if drop ret end
    dup strlen
    let a n in
        while n 0 > and-if a u8@ 32 <= end do 1 a+! -1 n+! end
        while n 0 > and-if a n + 1 - u8@ 32 <= end do -1 n+! end
        n 0 == if ret end
        n 5 <= if
            ct-tb-n @
            let s in
                n for a n r@ - + u8@ dup is? ['A'..'Z'] if 32 + end tb-byte end
                ct-tb s + n
                let la ln in
                    la ln "0" s= la ln "false" s= or la ln "no" s= or
                end
                ct-tb-n s !
                if ret end
            end
        end
        opt-rs 1 !
    end
end

# The value of the environment variable named a n (a C
# string), 0 when it is not set.
[*, a:ptr | n:int] -> [* | addr:ptr]
word env-value getenv if drop else 2drop 0 end end

# FNV-1a over the bytes.
[*, h:int, a:ptr | n:int] -> [* | h:int]
word fnv-bytes
    let a n in
        n for
            a n + r@ - u8@ bxor 0x100000001b3 *
        end
    end
end
wrapping

# path, or 0: where the helper whose source is addr n is kept between
# runs (a C string): l2s's cache directory ($XDG_CACHE_HOME/l2s, else
# $HOME/.cache/l2s), the file named by a hash of the source; 0 when there
# is no such directory (it is made as needed).
[*, addr:ptr | n:int] -> [* | path:ptr]
word helper-cache-path
    let a n in
        0xcbf29ce484222325 a n fnv-bytes
        pool-free @
        let h start in
            "XDG_CACHE_HOME" env-value dup if dup u8@ 0 == if drop 0 end end
            dup if
                dup strlen pool-append
            else
                drop "HOME" env-value dup 0 == if
                    drop 0 ret
                end
                dup strlen pool-append "/.cache" pool-str
            end
            # (each directory made, as needed)
            0 pool-byte start 0x1c0 syscall.mkdir drop pool-free pool-free @ 1 - !
            "/l2s" pool-str 0 pool-byte start 0x1c0 syscall.mkdir drop pool-free pool-free @ 1 - !
            "/helper-" pool-str
            ct-tb-n @
            let s in
                h 48 shr tb-hex4 h 32 shr tb-hex4 h 16 shr tb-hex4 h tb-hex4
                ct-tb s + ct-tb-n @ s - pool-append
                ct-tb-n s !
            end
            0 pool-byte
            start
        end
    end
end

# A request to the helper and its reply (a tag, 0, and the value).  While
# it runs C, C may call a word back (a callback's entry calls the word's
# stub, which in the helper asks l2s: tag 4, the word, its r12 and r13):
# the word runs here, in a context of its own on those stacks (shared
# memory), and the helper gets the r12 it leaves.
[*, op:int, any, y:ptr | z:ptr] -> [* | reply:any]
word helper-ask
    helper-hook @ dup if call ret end drop
    helper-io
    let op x y z b:HelperAsk in
        op b.op! x b.x! y b.y! z b.z!
        helper-out @ b HelperAsk.size write-all
        begin
            helper-in @ b 16 read-full not if
                "the helper calling C functions at compile time stopped (a fault in C code?)" fail-tok
            end
            b.op@ 4 == if
                helper-in @ b.y.addr 16 read-full not if
                    "the helper calling C functions at compile time stopped (a fault in C code?)" fail-tok
                end
                b.x@ b.y@ b.z@ ctx-run-for-helper
                b.op!
                helper-out @ b 8 write-all
                continue
            end
            b.x@ ret
        again
    end
end

# A word C called back in the helper (see helper-ask): run in a context of
# its own on the native stacks given, the VM's state as it was after.
[*, entry:Entry, r12:ptr | r13:ptr] -> [* | r12:any]
word ctx-run-for-helper
    ctx-cur @ ctx-vacant @
    let e sp rp me vac in
        0 ctx-block-size 3 0x4022 -1 0 syscall.mmap
        let blk in
            blk 0 < if "no memory to run a word C called back at compile time" fail-tok end
            blk e sp rp ctx-enter
            blk ctx-block-size syscall.munmap drop
        end
        vac not if me ctx-install end
    end
end

# The helper running (built and started the first time).
[*] -> [*]
word helper-init
    helper-in @ helper-hook @ or if
        ret
    end
    mem-share
    mem-fd @ 0 < if
        "cannot call C functions at compile time: l2s's memory cannot be shared" fail-tok
    end
    asm-init
    begin
        # (kept from an earlier run when its source is the same)
        helper-text 2dup helper-cache-path helper-bin swap !
        # (and held, so that no other l2s cleans it away while it runs)
        helper-bin @ dup if dup strlen cache_use_file 0 >= else drop 0 end if
            2drop break
        end
        # (written by l2s itself, with its own assembler)
        2drop 1 asm-tmp drop helper-elf
        dup 0 == if
            drop
            # (into the cache: copied beside its name, then renamed, so that
            # another l2s sees it complete or not at all)
            helper-bin @ if
                helper-bin @ dup strlen pool-free @
                let ca cn start in
                    ca cn pool-append "." pool-str
                    ct-tb-n @
                    let s in
                        syscall.getpid tb-dec
                        ct-tb s + ct-tb-n @ s - pool-append
                        ct-tb-n s !
                    end
                    pool-free @ start -
                    let pn in
                        ct-tb-n @
                        let s in
                            "cp" tb-append 1 asm-tmp tb-quoted start pn tb-quoted
                            " && mv -f" tb-append start pn tb-quoted ca cn tb-quoted
                            " >/dev/null 2>&1 || rm -f" tb-append start pn tb-quoted
                            ct-tb s + ct-tb-n @ s - sh-run
                            ct-tb-n s !
                        end
                    end
                    0 != if helper-bin 0 ! else cache_clean_sometimes end
                    pool-free start !
                end
            end
            break
        end
        drop
        "cannot call C functions at compile time: the helper cannot be built" fail-tok
    again
    helper-bin @ 0 == if
        1 asm-tmp drop helper-bin swap ! helper-tmp 1 !
    else
        helper-tmp 0 !
        1 asm-tmp drop syscall.unlink drop
    end
    # (two pipes: requests, replies)
    # (close-on-exec: the helper has only its own ends, as 3, 4 and 5,
    # and sees the end of its requests when l2s ends)
    helper-io
    let b in
        b 0 FdPair.[] 0x80000 syscall.pipe2 drop
        b 1 FdPair.[] 0x80000 syscall.pipe2 drop
        b FdPair.in@ b FdPair.out@ b 1 FdPair.[] dup FdPair.in@ swap FdPair.out@
        let qr qw pr pw in
            helper-bin @ asm-cmd
            let path args in
                args path ! args 8 + 0 !
                syscall.fork
                dup 0 == if
                    drop
                    mem-fd @ 100 syscall.dup2 drop
                    qr 101 syscall.dup2 drop
                    pw 102 syscall.dup2 drop
                    100 3 syscall.dup2 drop
                    101 4 syscall.dup2 drop
                    102 5 syscall.dup2 drop
                    path args envp syscall.execve drop
                    127 syscall.exit
                end
                dup 0 < if
                    "cannot call C functions at compile time: cannot start the helper" fail-tok
                end
                # (its pid, where the stubs' dispatch reads it: see ctx-dispatch)
                ctx-dispatch ctx-helper-pid-at swap !
            end
            qr syscall.close drop pw syscall.close drop
            helper-out qw ! helper-in pr !
            # (the region's address, where it maps l2s's memory)
            b l2s-base @ !
            qw b 8 write-all
            # (ready: its memory mapped; its file no longer needed; a reply
            # is a tag, 0, and the value)
            pr b 16 read-full not if
                "cannot call C functions at compile time: the helper did not start" fail-tok
            end
            helper-tmp @ if helper-bin @ syscall.unlink drop end
        end
    end
end

# The helper (helper-text), written to the path as a
# dynamic executable by l2s itself, its code its own assembler's: one
# segment at 0x400000 (headers, the loader's name, the dynamic symbols
# and strings, a hash table, a relocation, the slot at 0x400200 dlsym's
# address goes in, the dynamic section, the code at 0x400300); libc.so.6
# and libm.so.6 needed (dlsym finds the functions in them), dlsym its one
# import.  0, or 1 when it cannot be.
[* | path:ptr] -> [* | status:int]
word helper-elf
    helper-text oa-resolver @ 0x400000 0x300
    let path ta tn ores base org in
        oa-resolver 0 !
        tn 64 * 65536 + dup halloc
        let room b:HelperElf in
            b room 0 fill-bytes
            ta tn base org + b org + room org - oa-flat
            oa-resolver ores !
            dup 0 == if drop oa-free b hfree 1 ret end
            org +
            let total in
                oa-free
                # (the ELF header: an executable, x86-64, 5 program headers)
                b.hdr.addr 0x464c457f u32! 4 2 b.hdr.ident![] 5 1 b.hdr.ident![] 6 1 b.hdr.ident![]
                2 b.hdr.type! 62 b.hdr.machine! 1 b.hdr.version!
                base org + b.hdr.entry! 64 b.hdr.phoff!
                64 b.hdr.ehsize! 56 b.hdr.phentsize! 5 b.hdr.phnum! 64 b.hdr.shentsize!
                # (PT_PHDR, PT_INTERP, PT_LOAD (all of it, rwx), PT_DYNAMIC,
                # PT_GNU_STACK)
                0 b.ph[] 6 4 b.ph.offset base b.ph.offset + 280 280 8 helper-phdr
                1 b.ph[] 3 4 b.interp.offset base b.interp.offset + 28 28 1 helper-phdr
                2 b.ph[] 1 7 0 base total total 0x1000 helper-phdr
                3 b.ph[] 2 6 b.dyn.offset base b.dyn.offset + 192 192 8 helper-phdr
                4 b.ph[] 0x6474e551 6 0 0 0 0 16 helper-phdr
                b.interp.addr "/lib64/ld-linux-x86-64.so.2" memcpy 2drop
                1 b.strs[] "libc.so.6" memcpy 2drop
                11 b.strs[] "libm.so.6" memcpy 2drop
                21 b.strs[] "dlsym" memcpy 2drop
                # (symbol 1: dlsym, a global function, undefined)
                1 b.syms[] dup 21 ElfSym.name! 0x12 ElfSym.info!
                # (the hash table: one bucket, two chains)
                0 1 b.hash![] 1 2 b.hash![] 2 1 b.hash![]
                # (R_X86_64_GLOB_DAT of symbol 1 at the slot)
                base b.slot.offset + b.rela.offset! 0x100000006 b.rela.info!
                0 b.dyn[] 1 1 helper-dyn 1 b.dyn[] 1 11 helper-dyn
                2 b.dyn[] 4 base b.hash.offset + helper-dyn 3 b.dyn[] 5 base b.strs.offset + helper-dyn
                4 b.dyn[] 6 base b.syms.offset + helper-dyn 5 b.dyn[] 10 27 helper-dyn
                6 b.dyn[] 11 24 helper-dyn 7 b.dyn[] 7 base b.rela.offset + helper-dyn
                8 b.dyn[] 8 24 helper-dyn 9 b.dyn[] 9 24 helper-dyn
                10 b.dyn[] 21 0 helper-dyn
                path 0x241 0x1ed syscall.open
                dup 0 < if drop b hfree 1 ret end
                let fd in
                    fd b total write-all
                    fd syscall.close drop
                end
                b hfree
                0
            end
        end
    end
end

# A program header (vaddr its physical address too).
[*, at:ElfPhdr, type:int, flags:int, off:int, vaddr:int, filesz:int, memsz:int | align:int] -> [*]
word helper-phdr
    let at:ElfPhdr ty fl off va fs ms al in
        ty at.type! fl at.flags! off at.offset!
        va at.vaddr! va at.paddr! fs at.filesz! ms at.memsz! al at.align!
    end
end

# A dynamic section entry.
[*, at:ElfDyn, tag:int | value:int] -> [*]
word helper-dyn let at:ElfDyn tag v in tag at.tag! v at.val! end end

# The code calling the extern (its arguments on the
# data stack, as a compiled program calls it; extra: a variadic one's
# count of extra arguments).
[*, entry:Entry | extra:int] -> [* | code:any]
word extern-code
    let e:Entry x in
        # (its text as a call in a word, made in a buffer of its own)
        obuf @ on @ pushed @ lit-at @ lit-end @ lit-val @
        let ob o pu la le lv in
            obuf cap-buf ! on 0 ! pushed -1 !
            lit-at 0 ! lit-end 0 ! lit-val x !
            e put-extern-call
            cap-buf on @ ct-str
            obuf ob ! on o ! pushed pu ! lit-at la ! lit-end le ! lit-val lv !
        end
        # (the function's address, found by the helper, in a cell)
        data-next @ dup 16 + data-next swap !
        let txt slot in
            ct-tb-n @
            let s in
                e put-symbol-tb
                0 tb-byte
                # (a function pointer's word names none: its address is an argument)
                e.body@ as ExternSig fnptr-extern? if 1 else 1 s ct-tb + 0 0 helper-ask end
                ct-tb-n s !
            end
            dup 0 == if
                ct-tb-n @
                let s in
                    "extern '" tb-append e.name@ e.name_len@ tb-append "' is not a function in this process" tb-append
                    s tb-take str-text fail-tok
                end
            end
            slot swap !
            # (assembled by the own assembler, as an :asm word's, else nasm)
            txt slot extern-code-own dup if ret end drop
            ct-tb-n @
            let s in
                "bits 64\ndefault rel\norg " tb-append code-next @ tb-dec '\n' tb-byte
                0 code-next @ put-equs
                "__l2s_word:\n" tb-append
                txt slot extern-code-lines
                ct-tb s + ct-tb-n @ s - asm-nasm
                ct-tb-n s !
                not if
                    "an extern's call at compile time cannot be assembled" fail-tok
                end
            end
        end
        code-next @ code-limit code-next @ - asm-read
        dup 0 < if
            "out of memory for code at compile time" fail-tok
        end
        code-next @
        let len c in
            code-next c len + 15 + -16 band !
            c
        end
    end
end

# The call's code (its text, the C function called through the slot)
# and a ret, in the text buffer.
[*, text:StrRec | slot:ptr] -> [*]
word extern-code-lines
    let txt slot in
        txt str-text
        let p e2 in
            p e2+!
            while p e2 < do
                p
                let q in
                    while q e2 < and-if q u8@ '\n' != end do
                        1 q+!
                    end
                    q p - 10 >= and-if p 10 "    call $" s= end if
                        "    mov r11, " tb-append slot tb-dec "\n    call qword [r11]\n" tb-append
                    else
                        p q p - tb-append '\n' tb-byte
                    end
                    q 1 + p!
                end
            end
        end
        "    ret\n" tb-append
    end
end

# The call's code assembled by the own assembler where compile-time code
# goes (0: it does not take it).
[*, text:StrRec | slot:ptr] -> [* | code:any]
word extern-code-own
    let txt slot in
        ct-tb-n @
        let s in
            "default rel\n__l2s_word:\n" tb-append
            txt slot extern-code-lines
            oa-resolver @ &ct-label-at oa-resolver swap !
            let ores in
                ct-tb s + ct-tb-n @ s - code-next @ code-next @
                code-limit code-next @ - oa-flat
                oa-resolver ores !
            end
            oa-free
            ct-tb-n s !
            dup 0 == if ret end
            code-next @
            let len c in
                code-next c len + 15 + -16 band !
                c
            end
        end
    end
end

# extern-code, made once for each.
[*, entry:Entry | extra:int] -> [* | code:any]
word extern-code-once
    over as int over 32 shl +
    let e x key in
        njit @ for
            asm-jit njit @ r@ - JitCode.[]
            dup JitCode.key@ key == if
                JitCode.code@ ret
            end
            drop
        end
        e x extern-code
        asm-jit njit @ JitCode.[] dup key JitCode.key! over JitCode.code!
        njit njit @ 1 + !
    end
end

# The extern's C name, in the text buffer.
[* | entry:Entry] -> [*]
word put-symbol-tb
    dup Entry.name@ swap Entry.name_len@
    let a n in
        n
        while dup 0 > and-if dup 1 - a + u8@ '.' != end do
            1 -
        end
        a over + n rot - tb-append
    end
end

# The extern called at compile time: a string (or a token) as the address of
# its text, nil as 0.
[* | entry:Entry] -> [*]
word extern-run
    bc-on @ if dup bc-extern-note end
    dup Entry.body@
    let e sig:ExternSig in
        helper-init asm-place ct-held-n 1 +!
        0
        sig.variadic@ if
            drop cpop-int
            dup 0 < if
                "a variadic extern's argument count must not be negative" fail-tok
            end
        end
        let x in
            sig.bare@ if 0 else sig.count@ end x +
            e x extern-code-once
            "dstack_top" sym-find as ptr "rstack_top" sym-find as ptr
            let argc fn top rtop in
                ct-sp @ ct-floor @ - 16 / argc < if
                    "compile-time stack underflow" fail-tok
                end
                top argc 8 * -
                let sp in
                    argc for
                        sp argc r@ - 8 * +
                        cpop
                        let k v in
                            k 0 == if
                                v !
                            else
                                k 1 == if
                                    v StrRec.size + !
                                else
                                    k 3 == if
                                        v TokenValue.text@ StrRec.size + !
                                    else
                                        k 7 == if
                                            0 !
                                        else
                                            drop "an extern takes an integer or a string at compile time" fail-tok
                                        end
                                    end
                                end
                            end
                        end
                    end
                    2 fn sp rtop helper-ask
                    dup top > if
                        "an extern at compile time left its data stack" fail-tok
                    end
                    let nsp in
                        top nsp - 8 /
                        let nres in
                            nres for
                                top nres r@ - 1 + 8 * - @ cpush-int
                            end
                        end
                    end
                end
            end
        end
    end
end
