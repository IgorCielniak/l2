# Of l2s.sl, the compiler, which imports this file in its place: the built-ins, language
# packs, compiled code run in the compiler.

import errno.sl only strerror

# ---- The built-ins

# What remaining-count counted last: of the reader's text, read as it reads
# now (see rem-key), and where some of its tokens are.
struct LeftMark
    field at ptr
    field before int        # the tokens before it
end
struct TokensLeft
    field whole int         # the count is of all the text
    field end ptr           # src-end,
    field file File*
    field nseps int
    field raw_bq int
    field hooks int         # and whether hooks are live, as it was read
    field count int         # the tokens counted
    field nmarks int
    field marks LeftMark 1  # each REM_STEP-th one (REM_MAX of them)
end

# The list literals compile-time code has open (ct-lsts).
struct OpenLists
    field count int
    field room int
    field bases ptr 1       # where each began on the stack
end

# A returns-twice word's call (see "A word that returns twice").
struct TwBlock
    field next TwBlock*
    field key int           # the value on top as it was called
    field again int         # it returned once
    field sp ptr            # the data stack at the second return
    field regs int 8        # l2s's rsp, return address, r12, r13, rbp, rbx, r14, r15
    field native ptr        # the native stack tw-run was called with
    field ctx ptr           # the context (0: none)
    field cells int 12      # tw-cells's values
    field ct_sp ptr         # the compile-time stack after the first return
    field ip int            # the op after
    field lists int         # the list literals open
    field depth int         # the depth of the time report's tree
    field pad int 2
    field vm int 3840      # ctx-save's record
    field stack int 4096   # the native stack (its top cell the block)
end

# A label placed in compile-time memory (asm-syms).
struct AsmSym
    field name StrRec*
    field at ptr
end

# Code made (asm-jit): an :asm word's, by its entry, or an extern's, by its
# entry and count of extra arguments (see extern-code-once).
struct JitCode
    field key int
    field code ptr
end

# The labels of a batch of data lines (asm-scr).
struct LabelBatch
    field count int
    field names Text 1
end

# What an :asm word's body needs (asm-need-tab).
struct BodyFacts
    field body StrRec*
    field need int          # asm-need's result
    field plain int         # asm-plain?'s
    field pad int
end

# The runtime's stacks' places (rt-syms, after sym-gen).
struct StackSyms
    field gen int           # sym-gen as they were looked up
    field dstack ptr
    field dstack_top ptr
    field rstack_top ptr
end

# The kernel's records of a signal's handler, a signal stack and a timer.
struct SigAction
    field handler ptr
    field flags int
    field restorer ptr
    field mask int
end
struct SigStack
    field at ptr
    field flags int
    field size int
end
struct Interval
    field every_s int
    field every_ns int
    field first_s int
    field first_ns int
end

# A map's key and its place in it, sorted for repr.
struct KeyAt
    field key StrRec*
    field index int
end

# The name of a definition cloned or renamed, its place in the source
# (na-tab).
struct OldName
    field entry Entry*
    field at ptr
end

# A pipe's two ends, as the kernel gives them.
struct FdPair
    field in i32            # (read from)
    field out i32
end

# A request to the C helper; a reply is a tag and, in x, its value (see
# helper-ask).
struct HelperAsk
    field op int
    field x int
    field y int
    field z int
end

# A restore point (rpoints).
struct RecPoint
    field id int
    field stage int         # 1 parse, 2 emit, 3 and 4 an event's (see rec-stage-name)
    field pos int
    field lexeme StrRec*
    field line int
    field col int
end

# The marks of a file's text (ow-tab): a place for each 64 bytes of it
# the walks of text-origin passed.
struct OriginWalk
    field text ptr
    field prefixes int      # the prefixes put in the texts then (ains-n)
    field count int
    field room int
    field marks ptr
end

# A place of a text: the byte, its code points, line and column.
struct OriginMark
    field at int
    field off int
    field line int
    field col int
end

# A macro's output in the text a running macro's body emits (xp-tab).
struct MacroOutput
    field start int
    field end int
    field entry Entry*
    field trig ptr          # the token that called it
    field trig_len int
    field template ptr
    field copied ptr        # the text copied
    field pad int
end

# A text ct-definition-register-source read (rs-regs).
struct ReadText
    field at ptr
    field len int
    field by WordRun*       # the word that read it
end

# A macro's expansion's text (mt-tab).
struct MacroText
    field start ptr
    field end ptr
end

# An :asm, const, extern or callback declaration's text (ds-tab).
struct DefText
    field entry Entry*
    field start ptr
    field end ptr
end

# The text of a definition whose body was set, by its name (sbo-tab).
struct BodyText
    field name ptr
    field name_len int
    field start ptr
    field end ptr
    field effect ptr        # the effect above it (0: none)
end

# The executable helper-elf makes; its code follows.
struct HelperElf
    field hdr ElfHdr
    field ph ElfPhdr 5
    field pad int
    field interp u8 32      # the loader's name
    field strs u8 32        # libc.so.6 at 1, libm.so.6 at 11, dlsym at 21
    field syms ElfSym 2
    field hash u32 6
    field rela ElfRela
    field slot ptr 2        # dlsym's address goes in the first
    field dyn ElfDyn 12
    field pad2 int 6
end

# A parser session (sessions).
struct Session
    field id int
    field pos int           # the position at its start
    field injected int      # the states with text injected then
end

[*] -> [* | stage:int]
word cpop-stage
    cpop
    let k v in
        k 1 == if
            v str-text "reader" s= if
                0 ret
            end
            v str-text "grammar" s= if
                1 ret
            end
        end
        # (the word's family is its code)
        ct-tb-n @
        let s in
            ct-tb-n @ tb-top-frame
            let f in
                f ct-tb + ct-tb-n @ f - 2dup "ct-rewrite-rule-get-" starts_with? if
                    2drop "[rewrite-query-invalid] "
                else
                    2dup "ct-rewrite-run-on-list" s= >r "ct-rewrite-dry-run" s= r> or if
                        "[rewrite-input-invalid] "
                    else
                        "[rewrite-control-invalid] "
                    end
                end
                ct-tb-n f !
                tb-append
            end
            tb-top-frame ": stage must be \"reader\" or \"grammar\", got " tb-append k v py-repr
            s tb-take str-text rw-error
        end
    end
end

[*] -> [* | id:int]
word cpop-handle
    cpop swap
    let v k in
        k 9 != if
            ct-tb-n @
            let s in
                "[rewrite-handle-invalid] " tb-append tb-top-frame " expects a RewriteHandle, got " tb-append
                k kind-text tb-append
                s tb-take str-text rw-error
            end
        end
        v
    end
end

[*, stage:int | named:int] -> [*]
word b-rw-add 0 b-rw-add-own end

# (a pack's: its name under the rule's).
[*, stage:int, named:int | pack?:int] -> [*]
word b-rw-add-own
    rw-init
    let st named popack in
        cpop cpop
        let rk rv pk pv in
            0
            named if
                drop
                cpop
                let nk nv in
                    nk 1 != or-if nv @ 0 == end if
                        ct-tb-n @
                        let s in
                            "[rewrite-name-invalid] " tb-append tb-top-frame
                            ": rule name must be a nonempty string, got " tb-append nk nv py-repr
                            s tb-take str-text rw-error
                        end
                    end
                    nv
                end
            end
            let nm in
                # (a pack's: the pack before the rule)
                popack if
                    st if
                        "ct-lang-add-grammar-rewrite-named"
                    else
                        "ct-lang-add-reader-rewrite-named"
                    end
                    cpop-pack
                else
                    0
                end
                pk pv "pattern" rw-strings rk rv "replacement" rw-strings
                let own pat rep in
                    9 st nm pat rep own rw-register cpush
                end
            end
        end
    end
end

[*] -> [*]
word b-rw-remove
    rw-init
    cpop-handle
    let id in
        0
        let st in
            while st 2 < do
                0
                let i in
                    while i st rw-n @ < do
                        st rw-arr i 8 * + @ Rule.id@ id == if
                            rw-changed
                            while i 1 + st rw-n @ < do
                                st rw-arr i 8 * + st rw-arr i 1 + 8 * + @ !
                                1 i+!
                            end
                            st rw-n dup @ 1 - !
                            rw-total rw-total @ 1 - !
                            1 cpush-int ret
                        end
                        1 i+!
                    end
                end
                1 st+!
            end
        end
        0 cpush-int
    end
end

# The rules no pack owns removed.
[* | stage:int] -> [*]
word b-rw-clear
    rw-init
    rw-changed
    0 0 0
    let st kept removed i in
        while i st rw-n @ < do
            st rw-arr i 8 * + @
            dup Rule.pack@ if
                st rw-arr kept 8 * + swap !
                1 kept+!
            else
                drop
                1 removed+!
            end
            1 i+!
        end
        st rw-n kept !
        rw-total rw-total @ removed - !
        removed cpush-int
    end
end

# [{handle, name} ...] in registration order.
[* | stage:int] -> [*]
word b-rw-list -1 rw-listing 2 swap cpush end

# The stage's rules (the pack's; -1: all) as
# [{handle, name} ...], in registration order.
[*, stage:int | pack:any] -> [* | list:CtList]
word rw-listing
    rw-init
    list-make -1
    let st own l last in
        begin
            0 0
            let best:Rule i in
                while i st rw-n @ < do
                    st rw-arr i 8 * + @
                    let r:Rule in
                        r.order@ last > own -1 == r.pack@ own == or and if
                            best 0 == if
                                r best!
                            else
                                r.order@ best.order@ < if
                                    r best!
                                end
                            end
                        end
                    end
                    1 i+!
                end
                best 0 == if
                    break
                end
                map-make
                let m in
                    m "handle" 9 best.id@ map-sput
                    m "name" 1 best.name@ map-sput
                    l 8 m list-push
                end
                best.order@ last!
            end
        again
        l
    end
end

# ct-rewrite-rule-set-<prop>.
[*, addr:ptr | n:int] -> [*]
word b-rw-set
    rw-init
    let pa pn in
        cpop cpop-handle
        let vk vv id in
            # (the message shows the value's repr)
            pa pn "priority" s= vk 0 != and if
                vk vv "[rewrite-mutation-invalid] ct-rewrite-rule-set-priority: priority must be an integer" 1 type-fail
            end
            pa pn "enabled" s= vk 0 != and if
                vk vv "[rewrite-mutation-invalid] ct-rewrite-rule-set-enabled: enabled must be an integer or boolean" 1 type-fail
            end
            pa pn "pipeline" s= if
                vk 1 != or-if vv @ 0 == end if
                    vk vv "[rewrite-mutation-invalid] ct-rewrite-rule-set-pipeline: pipeline must be a nonempty string" 1 type-fail
                end
            end
            pa pn "guard" s= vk 7 != and if
                vk 1 != or-if vv @ 0 == end if
                    vk vv "[rewrite-mutation-invalid] ct-rewrite-rule-set-guard: guard must be nil or a nonempty handler name" 1 type-fail
                end
            end
            id rw-resolve
            let r:Rule in
                r 0 == if
                    0 cpush-int ret
                end
                rw-changed
                pa pn "priority" s= if
                    vv r.priority!
                    r.stage@ rw-sort
                end
                pa pn "enabled" s= if
                    vv 0 != r.enabled!
                end
                pa pn "pipeline" s= if
                    vv r.pipeline!
                end
                pa pn "guard" s= if
                    vk 7 == if 0 else vv end r.guard!
                end
                1 cpush-int
            end
        end
    end
end

# ct-rewrite-rule-get-<prop>.
[*, addr:ptr | n:int] -> [*]
word b-rw-get
    rw-init
    cpop 0
    let pa pn tk tv r:Rule in
        tk 9 == if
            tv rw-resolve r!
        else
            tk 1 != if
                ct-tb-n @
                let s in
                    "[rewrite-handle-invalid] " tb-append tb-top-frame
                    " expects a RewriteHandle or a stage and rule name, got " tb-append tk kind-text tb-append
                    s tb-take str-text rw-error
                end
            end
            tv @ 0 == if
                ct-tb-n @
                let s in
                    tb-top-frame ": rule name must be nonempty" tb-append
                    s tb-take str-text rw-error
                end
            end
            cpop-stage 0 0
            let st found i in
                while i st rw-n @ < do
                    st rw-arr i 8 * + @
                    dup Rule.name@ str-text tv str-text s= if
                        r!
                        1 found+!
                    else
                        drop
                    end
                    1 i+!
                end
                found 1 > if
                    ct-tb-n @
                    let s in
                        st stage-name tb-append " rewrite name '" tb-append tv str-text tb-append
                        "' is ambiguous" tb-append
                        s tb-take str-text rw-error
                    end
                end
            end
        end
        r 0 == if
            7 0 cpush 0 cpush-int ret
        end
        pa pn "priority" s= if
            r.priority@ cpush-int
        end
        pa pn "enabled" s= if
            r.enabled@ cpush-int
        end
        pa pn "pipeline" s= if
            1 r.pipeline@ cpush
        end
        pa pn "guard" s= if
            r.guard@ if 1 r.guard@ else 7 0 end cpush
        end
        1 cpush-int
    end
end

[*] -> [*]
word b-rw-set-pipeline
    rw-init
    "[rewrite-control-invalid] ct-rewrite-set-pipeline-active: enabled must be an integer or boolean" 0 cpop-int-as
    0 !=
    cpop
    over 1 != or-if dup @ 0 == end if
        over over "[rewrite-control-invalid] ct-rewrite-set-pipeline-active: pipeline must be a nonempty string" 1 type-fail
    end
    nip
    cpop-stage
    let en nm st in
        rw-changed
        st 8 * rw-pipes + @
        0
        let l i in
            while i l @ < do
                l i list-at Value.payload@ str-text nm str-text s= if
                    en not if
                        l i list-delete
                    end
                    ret
                end
                1 i+!
            end
            en if
                l 1 nm list-push
            end
        end
    end
end

[*] -> [*]
word b-rw-pipelines
    rw-init
    cpop-stage 8 * rw-pipes + @
    list-make 0
    let src l i in
        while i src @ < do
            l src i list-at Value.payload@ sorted-insert
            1 i+!
        end
        2 l cpush
    end
end

[*] -> [*]
word b-rw-scope-push
    rw-init
    rw-scope @ 0 == if
        rw-scope list-make !
    end
    rw-scope @ 2 rw-pipes @ list-copy list-push
    rw-scope @ 2 rw-pipes 8 + @ list-copy list-push
    rw-scope @ @ 2 / cpush-int
end

[*] -> [*]
word b-rw-scope-pop
    rw-init
    rw-scope @ 0 == if
        0 cpush-int ret
    end
    rw-scope @ @ 0 == if
        0 cpush-int ret
    end
    rw-changed
    rw-scope @
    let l in
        rw-pipes 8 + l l @ 1 - list-at Value.payload@ !
        rw-pipes l l @ 2 - list-at Value.payload@ !
        l l @ 2 - !
    end
    1 cpush-int
end

# ct-rewrite-run-on-list (0) or -dry-run (1).
[* | haslimit:int] -> [*]
word b-rw-run
    rw-init
    let haslimit in
        rw-max @
        haslimit if
            drop cpop
            over 0 != or-if dup 0 < end if
                over over "[rewrite-input-invalid] ct-rewrite-dry-run: max_steps must be a nonnegative integer" 1 type-fail
            end
            nip
        end
        cpop rw-input-list cpop-stage
        let lim l st in
            st l lim rw-simulate
        end
    end
end

# (the limit of nested macro and rewrite expansions)
[*] -> [*]
word b-exp-limit
    cpop
    over 0 != or-if dup 1 < end if
        over over "[ct-argument-invalid] ct-expansion-set-depth-limit expects a positive integer" 1 type-fail
    end
    nip
    exp-limit swap !
end

[*] -> [*]
word b-rw-max-steps
    rw-init
    cpop
    over 0 != or-if dup 0 < end if
        over over "[rewrite-control-invalid] ct-rewrite-set-max-steps: limit must be a nonnegative integer" 1 type-fail
    end
    nip
    rw-max swap !
end

global bq-close     # the backtick that closes the quotation ct-parser-consume took the first one of

# The token is a backtick ct-parser-consume took: the place of the one that
# closes its quotation kept (when it is not that one, and there is one).
[*] -> [*]
word bq-note
    tok @ bq-close @ == if ret end
    lex-state tok-count @ lexscan @
    let c e l d mf t n tl otc ls in
        lexscan 1 !
        cur t ! scan-quotation
        cur @ 1 - dup t > and-if dup u8@ '`' == end if bq-close! else drop end
        lexscan ls !
        c e l d mf t n tl lex-leave tok-count otc !
    end
end

# A token read to look ahead of ct-parser-consume: a quotation whole, but
# the backtick that closes the one it is in alone.
[*] -> [*]
word ahead-token
    made-next if ret end
    raw-bq 1 ! token raw-bq 0 !
    tok-len @ 1 == and-if tok @ u8@ '`' == tok @ bq-close @ != and end if
        cur tok @ ! tok-count tok-count @ 1 - ! token
    end
end

# ct-parser-peek: the token offset places on (a quotation is its backticks and
# its tokens), or nil.
[*] -> [*]
word b-peek
    flush-direct
    cpop
    let k v in
        k 0 != if
            ct-tb-n @
            let s in
                "[ct-argument-type] ct-parser-peek expects an integer offset, got " tb-append k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
        v
    end
    dup 0 < if
        ct-tb-n @
        let o s in
            "[ct-argument-invalid] ct-parser-peek: offset must not be negative, got " tb-append o tb-dec
            s tb-take str-text fail-tok
        end
    end
    lex-state tok-count @
    let k c e l d mf t n tl otc in
        begin
            ahead-token
            tok-len @ 0 == if
                c e l d mf t n tl lex-leave tok-count otc !
                7 0 cpush ret
            end
            quote-tok? if
                tok @ tok-len @ ct-str syntax-tokens
                let q in
                    k q @ < if
                        q k list-at val@
                        c e l d mf t n tl lex-leave tok-count otc !
                        cpush ret
                    end
                    k q @ - k!
                end
            else
                k 0 == if
                    3 tok-value
                    c e l d mf t n tl lex-leave tok-count otc !
                    cpush ret
                end
                -1 k+!
            end
        again
    end
end

# ct-parser-remaining: the tokens left (a quotation counted as its backticks
# and tokens).
[*] -> [*]
word b-remaining remaining-count cpush-int end

[*] -> [* | p:ptr:rax]
inline :asm rem-rec { lea rax, [rel l2s_vars + 0x4ac0] } ;   # what remaining-count counted last (see rem-key)

[*] -> [* | int]
inline word REM_STEP 256 end
[*] -> [* | int]
inline word REM_MAX 65536 end

[*] -> [* | p:ptr:rax]
inline :asm line-rec { lea rax, [rel l2s_vars + 0x4ac8] } ;   # file-line-of's last answer: file, its text, the place, the line

# The record is of the reader's text, read as it reads now (else it is made
# so, with nothing counted).
[* | rec:TokensLeft] -> [* | rec:TokensLeft]
word rem-key
    let r:TokensLeft in
        r.whole@ r.end@ src-end @ == and r.file@ file @ == and r.nseps@ nseps @ == and
        r.raw_bq@ raw-bq @ == and r.hooks@ hooks-live? == and not if
            0 r.whole! src-end @ r.end! file @ r.file! nseps @ r.nseps!
            raw-bq @ r.raw_bq! hooks-live? r.hooks! 0 r.count! 0 r.nmarks!
        end
        r
    end
end

# Nothing counted (the text or how it is read changes), nor a line.
[*] -> [*]
word rem-forget
    rem-rec @ dup if 0 TokensLeft.end! else drop end
    line-rec @ dup if 0 ! else drop end
end

# The first token with its place kept that is not before the reader.
[* | rec:TokensLeft] -> [* | k:int]
word rem-find
    0 over TokensLeft.nmarks@
    let r:TokensLeft lo hi in
        while lo hi < do
            lo hi + 1 shr
            let m in
                m r.marks[] LeftMark.at@ cur @ < if m 1 + lo! else m hi! end
            end
        end
        lo
    end
end

# The tokens left in the input (none of them read).  The ones of the text
# itself are read once: the next count reads up to the first with its place
# kept (a q( ) asks four times, and a count of all the text each time
# took most of a big program's build).
[*] -> [* | n:int]
word remaining-count
    flush-direct
    rem-rec @ 0 == if rem-rec TokensLeft.size REM_MAX LeftMark.size * + zero-pages ! end
    tok-count @ lex-state 0 -1
    let tc c e l d mf t n tl cnt k in
        # (gone back: the log has those up to where it was)
        tc pl-top @ < if pl-top @ pos-state if pl-top @ tc - cnt! end end
        begin
            # (in the file's own text, which stays as it is)
            mdepth @ mfloor @ == file @ 0 != and and-if src-end @ file @ File.end@ == end if
                k 0 < if rem-rec @ rem-key rem-find k! end
                rem-rec @
                let r:TokensLeft in
                    r.whole@ if
                        while k r.nmarks@ < and-if k r.marks[] LeftMark.at@ cur @ < end do 1 k+! end
                        k r.nmarks@ < and-if k r.marks[] LeftMark.at@ cur @ == end if
                            cnt r.count@ + k r.marks[] LeftMark.before@ - cnt!
                            break
                        end
                    else
                        # (this one counts them)
                        r.count@ REM_STEP % 0 == r.nmarks@ REM_MAX < and if
                            r.nmarks@ r.marks[] cur @ LeftMark.at! r.nmarks@ r.marks[] cnt LeftMark.before!
                            1 r.nmarks+!
                        end
                        1 r.count+!
                    end
                end
            end
            token
            tok-len @ 0 == if
                rem-rec @ TokensLeft.whole@ 0 == k 0 >= and if rem-rec @ dup cnt TokensLeft.count! 1 TokensLeft.whole! end
                break
            end
            quote-tok? if
                tok @ tok-len @ ct-str syntax-tokens @ cnt+!
            else
                1 cnt+!
            end
        again
        c e l d mf t n tl lex-leave
        tok-count tc !
        cnt
    end
end

# ct-parser-set-pos [* | pos:any] -> [* | old-pos:any]: l2s moves to the input's
# end (where ct-parser-inject puts text, compiled after the input) and back

[*] -> [* | p:ptr:rax]
inline :asm tail-quiet { lea rax, [rel l2s_vars + 0x9d0] } ;   # the definitions compile-time code registered
                                        # are being compiled

[*] -> [* | p:ptr:rax]
inline :asm popped-n { lea rax, [rel l2s_vars + 0x37f8] } ;   # the compiler's blocks ct-control-pop took off (above ctl-n)
[*] -> [* | p:ptr:rax]
inline :asm ctl-pend { lea rax, [rel l2s_vars + 0x3800] } ;   # 1 + the ending a block taken off met, for the block it is in (0: none)
[*] -> [* | p:ptr:rax]
inline :asm tw-split { lea rax, [rel l2s_vars + 0x3818] } ;   # the rewrite window's first token is a quotation's backtick
[*] -> [* | p:ptr:rax]
inline :asm tw-orig { lea rax, [rel l2s_vars + 0x3820] } ;   # (7 cells) the lexer after that quotation
[*] -> [* | p:ptr:rax]
inline :asm cl-map { lea rax, [rel l2s_vars + 0x3808] } ;   # the frame whose close ops end places (0: none)
[*] -> [* | p:ptr:rax]
inline :asm cl-i { lea rax, [rel l2s_vars + 0x3810] } ;   # the close op of it being placed
[*] -> [* | p:ptr:rax]
inline :asm fe-rg { lea rax, [rel l2s_vars + 0x3860] } ;   # the texts of frontends' tokens: start, end, unit (24 bytes each)
[*] -> [* | p:ptr:rax]
inline :asm fe-rgn { lea rax, [rel l2s_vars + 0x3868] } ;   # how many
[*] -> [* | p:ptr:rax]
inline :asm hk-chg { lea rax, [rel l2s_vars + 0x3870] } ;   # the rules change because the token hooks do (rw-hook-changed)
[*] -> [* | p:ptr:rax]
inline :asm bq-open { lea rax, [rel l2s_vars + 0x3878] } ;   # the token is an unclosed quotation's backtick, for the hooks
[*] -> [* | p:ptr:rax]
inline :asm bq-noalt { lea rax, [rel l2s_vars + 0x3880] } ;   # an unclosed quotation is the error (no hook took its backtick)
[*] -> [* | p:ptr:rax]
inline :asm tg-ent { lea rax, [rel l2s_vars + 0x3888] } ;   # the ct-parser-set-token-hook hook's entry in the hook chain
[*] -> [* | p:ptr:rax]
inline :asm tg-id { lea rax, [rel l2s_vars + 0x3890] } ;   # its id (its place among the packs' hooks)
[*] -> [* | p:ptr:rax]
inline :asm tg-at { lea rax, [rel l2s_vars + 0x3898] } ;   # its index in the chain being run (-1: none)
[*] -> [* | p:ptr:rax]
inline :asm tg-bound { lea rax, [rel l2s_vars + 0x38a0] } ;   # the definition the ct-parser-set-token-hook hook runs
[*] -> [* | p:ptr:rax]
inline :asm hc-ent { lea rax, [rel l2s_vars + 0x38a8] } ;   # the definition hook-call runs next (0: the name's)
[*] -> [* | p:ptr:rax]
inline :asm ptr-reread { lea rax, [rel l2s_vars + 0x37e8] } ;   # an immediate word's address taken: read again as a runtime word

# Text compiled after the input (see compile-tail).
[*, addr:ptr | n:int] -> [*]
word tail-add
    let ta tn in
        ta tail tail-n @ + tn copy-bytes
        tail tail-n @ + tn rs-region-add
        tail tail-n @ + tn + '\n' u8!
        tail-n tail-n @ tn + 1 + !
    end
end

# A definition a library has as a runtime word, but kept out of the program:
# an immediate word (a runtime word too), or one compile-only only by
# compile-time words of names a runtime definition took over since (calls go
# to the definition seen at the end).
[* | entry:Entry] -> [* | bool]
word lib-reread?
    let e:Entry in
        e.kind@ 6 != e.seen@ 0 == or e.label@ -1 != or if 0 ret end
        e.flags@ 2 band if 0 ret end
        e.flags@ 5 band 1 == if 1 ret end
        taints e entry-no Taint.[]
        let t:Taint in
            t.has@ 1 != if 0 ret end
            t.name@ t.name_len@ find-name
            let c in
                c 0 == if 0 ret end
                c Entry.kind@ dup 5 != swap 6 != and
            end
        end
    end
end

# A word of the main file whose name is `main` written wrongly (Main, mian,
# man; min is a word of its own): 0 none.
[*] -> [* | entry:Entry]
word main-near
    nwords @ for i in
        dict i Entry.[] let e:Entry in
            e.name_len@ is? [3..5] e.kind@ 0 == and and-if e lw-rec Def.file@ input-file == end if
                e.name@ e.name_len@ let a n in
                    a n "min" s= not and-if a n "main" 1 osa 1 <= a n any-case-main? or end
                end
                if e ret end
            end
        end
    end
    0
end

# It is "main" but for its capitals.
[*, addr:ptr | n:int] -> [* | bool]
word any-case-main?
    4 != if drop 0 ret end
    let a in 1 4 for i in a i + u8@ 32 bor "main" drop i + u8@ == and end end
end

[* | entry:Entry] -> [*, addr:ptr | n:int]
word main-near-help
    ct-tb-n @
    let e:Entry s in
        "did you mean 'main'? The program starts at that word, and this one is '" tb-append e.name@ e.name_len@ tb-append "'" tb-append
        s tb-take str-text
    end
end

# --check of a file without main: checked as a library, all its words, as with
# --artifact obj, and a line that says so; a word whose name is nearly main is
# named, as a note at its place.
[*] -> [*]
word check-as-library
    "--check" given? opt-lib @ 0 == and "--artifact" given? not and opt-eff @ 0 == and dg-errs @ 0 == and not if ret end
    "main" find-name if ret end
    opt-lib 1 ! art-kind 3 ! opt-sg 0 !
    opt-dfmt @ not if "[note] no 'main': checked as a library\n" notice-out end
    main-near dup 0 == if drop ret end
    dup main-near-help rot lw-rec let a n d:Def in
        "note" "emission-main-missing" a n d.file@ file-abs-path str-text d.line@ d lw-col 4 dg-render
    end
end

# In a library, which has every runtime word: the definitions of lib-reread?
# read again after the input as runtime words, at the end (how many).
[*] -> [* | n:int]
word lib-reread
    nwords @ 0 0
    let top i n in
        while i top < do
            dict i Entry.[]
            let e in
                # (a library's runtime words, or the immediate words whose
                # address the program takes)
                e lib-reread? opt-lib @ e Entry.flags@ 0x400000000 band 0 != or and if
                    # (its text: the body's, from the token after its name
                    # to its end, its priority as it had it)
                    e Entry.ct@
                    let r:CtBody in
                        r and-if r.until@ r.start@ > end if
                            ct-tb-n @
                            let s in
                                e Entry.prio@ if "priority " tb-append e Entry.prio@ tb-dec " " tb-append end
                                "word " tb-append e Entry.name@ e Entry.name_len@ tb-append " " tb-append
                                r.start@ r.until@ r.start@ - tb-append
                                s tb-take str-text tail-add
                            end
                            # (the definition read again is the one checked)
                            taints e entry-no Taint.[] 0 Taint.has!
                            1 n+!
                        end
                    end
                end
            end
            1 i+!
        end
        n
    end
end

# The immediate words read again: one that runs compile-time built-ins is
# no runtime word either (left out, no error), one that calls a compile-only
# definition is (an error where it is emitted).
[* | top:any] -> [*]
word lib-reread-done
    dup
    let top i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                taints i Taint.[]
                let t:Taint in
                    t.has@ 1 == and-if t.name@ t.name_len@ find-name 0 == end if
                        top
                        let j in
                            while j 0 > do
                                -1 j+!
                                dict j Entry.[]
                                let o in
                                    o Entry.name@ o Entry.name_len@ e Entry.name@ e Entry.name_len@ s= o Entry.flags@ 1 band and o Entry.kind@ 6 == and if
                                        0 t.has! 0 j!
                                    end
                                end
                            end
                        end
                    end
                end
            end
            1 i+!
        end
    end
end

# Text of compile-time code's read after the input, as the input's file's.
[*, addr:ptr | n:int] -> [*]
word compile-late
    let t n in
        at-end 0 !
        cur t ! src-end t n + ! lineno 1 ! file input-file ! mfloor mdepth @ !
        pl-base
        compile-top
        file 0 !
    end
end

# The text compile-time code injected at the input's end, compiled
# after the input, and the structs' words that are used.
[*] -> [*]
word compile-tail
    # (the input's last token kept: the definitions are read apart)
    ltok @ ltok-len @ ltok-line @ ltok-file @
    tail-quiet @ tail-quiet 1 !
    begin
        while tail-n @ 0 > do
            tail-n @ ct-alloc tail-n @
            let t n in
                tail t n copy-bytes
                tail t n rs-moved
                tr-tab @ if t 0 tr-add tr-n 0 ! end
                tail-n 0 !
                t n compile-late
            end
        end
        sw-define not if break end
    again
    tail-quiet swap !
    ltok-file swap ! ltok-line swap ! ltok-len swap ! ltok swap !
end

# ct-definition-unregister-by-name: the selected definition taken
# away (the next of the name selected).
[* | bool] -> [*]
word b-unregister
    cpop-target
    let e:Entry in
        e 0 == if
            0 cpush-int ret
        end
        e.kind@ 1 == if
            0 cpush-int ret
        end
        "definition.candidates.changed" ev-wanted? "definition.selection.changed" ev-wanted? or
        dup if e def-record e.name@ e.name_len@ find-name else 0 0 end
        let ev before prev in
            e own-of -1 !
            e.name@ e.name_len@ reselect
            # (the candidate unregistered, what the name selects now)
            ev if
                e.name@ e.name_len@ find-name
                let cur in
                    "definition.candidates.changed" ev-wanted? if
                        map-make
                        let pl in
                            pl "operation" 1 "unregister" ct-str map-sput
                            pl "candidate" 11 e map-sput
                            pl "candidate-before" 8 before map-sput
                            pl "candidate-after" 7 0 map-sput
                            pl "name" 1 e.name@ e.name_len@ ct-str map-sput
                            prev if pl "previous-selected" 11 prev map-sput else pl "previous-selected" 7 0 map-sput end
                            cur if pl "selected" 11 cur map-sput else pl "selected" 7 0 map-sput end
                            "definition.candidates.changed" pl ev-publish-own
                        end
                    end
                    prev cur != "definition.selection.changed" ev-wanted? and if
                        map-make
                        let pl in
                            pl "name" 1 e.name@ e.name_len@ ct-str map-sput
                            prev if pl "previous-handle" 11 prev map-sput else pl "previous-handle" 7 0 map-sput end
                            cur if pl "selected-handle" 11 cur map-sput else pl "selected-handle" 7 0 map-sput end
                            pl "cause" 1 "unregister" ct-str map-sput
                            "definition.selection.changed" pl ev-publish-own
                        end
                    end
                end
            end
        end
        1 cpush-int
    end
end

# ---- Language packs
#
# A definition a pack (Pack) owns (own-tab: each definition's pack, 0 for
# none, -1 for one unregistered) is seen only while it is active.  Its
# rewrites are its rules (see Rewrites), and its token hooks (Hook) run on
# each token the parser dispatches, after the reader
# rewrites: the highest priority (then the latest) first, until one takes
# the token.  A handle of a hook is a value of kind 10 (its id).

# The definition's pack.
[* | entry:Entry] -> [* | addr:ptr]
word own-of entry-no 8 * own-tab + end

[* | pack:Pack] -> [* | bool]
word pack-active?
    dup Pack.removed@ if
        drop 0 ret
    end
    Pack.active@
end

# The definition can be seen (unowned, or its pack active).
[* | entry:Entry] -> [* | bool]
word entry-eligible?
    own-of @
    dup 0 == if
        drop 1 ret
    end
    dup -1 == if
        drop 0 ret
    end
    pack-active?
end

# The name's definition seen chosen again: the eligible one of
# the highest priority, then the newest.
[*, addr:ptr | n:int] -> [*]
word reselect
    over over bucket @ 0
    let a n e:Entry best:Entry in
        while e 0 != do
            e.name@ e.name_len@ a n s= if
                0 e.seen!
                e entry-eligible? if
                    best 0 == if
                        e best!
                    else
                        e.prio@ best.prio@ > if
                            e best!
                        end
                    end
                end
            end
            e.next@ e!
        end
        best if
            1 best.seen!
        end
    end
end

# entry, or 0: the pack's definition of the name.
[*, addr:ptr, n:int | pack:Pack] -> [* | entry:Entry]
word owned-entry
    let a n p in
        a n bucket @
        let e:Entry in
            while e 0 != do
                e.name@ e.name_len@ a n s= e own-of @ p == and if
                    e ret
                end
                e.next@ e!
            end
        end
        0
    end
end

# pack, or 0.
[* | name:StrRec] -> [* | pack:Pack]
word lang-find
    0
    let nm i in
        while i lp-n @ < do
            lp-tab i Pack.[]
            let p:Pack in
                p.removed@ 0 == if
                    p.name@ str-text nm str-text s= if
                        p ret
                    end
                end
            end
            1 i+!
        end
        0
    end
end

# A nonempty string ("WORD: WHAT must be a nonempty string, got <repr>"
# otherwise).
[*, kind:int, payload:any, wa:ptr, wn:int, qa:ptr | qn:int] -> [* | rec:ptr]
word check-pack-name
    let k v wa wn qa qn in
        k 1 != v 0 == or or-if
            v @ 0 ==
        end
        if
            ct-tb-n @
            let s in
                "[language-pack-invalid] " tb-append
                wa wn tb-append ": " tb-append qa qn tb-append " must be a nonempty string, got " tb-append
                k v py-repr
                s tb-take str-text rw-error
            end
        end
        v
    end
end

# A nonempty string popped (check-pack-name).
[*, wa:ptr, wn:int, qa:ptr | qn:int] -> [* | rec:ptr]
word cpop-pack-name
    let wa wn qa qn in
        cpop wa wn qa qn check-pack-name
    end
end

# A pack word's name argument over its pack: the pack checked first.
[*, wa:ptr, wn:int, qa:ptr | qn:int] -> [*, rec:ptr | pack:Pack]
word cpop-name-over-pack
    let wa wn qa qn in
        cpop wa wn cpop-pack
        let k v p in
            k v wa wn qa qn check-pack-name p
        end
    end
end

# A pack's name, of a pack that exists.
[*, wa:ptr | wn:int] -> [* | pack:Pack]
word cpop-pack
    let wa wn in
        wa wn "pack name" cpop-pack-name
        dup lang-find
        dup 0 == if
            drop
            ct-tb-n @
            let nm s in
                "[language-pack-unknown] " tb-append
                wa wn tb-append ": unknown language pack '" tb-append nm str-text tb-append "'" tb-append
                s tb-take str-text rw-error
            end
        end
        nip
    end
end

[*] -> [*]
word b-lang-create
    "ct-lang-create" "pack name" cpop-pack-name
    dup lang-find if
        drop 0 cpush-int ret
    end
    lp-tab lp-n @ Pack.[]
    let nm p:Pack in
        lp-n lp-n @ 1 + !
        nm p.name! 0 p.active! map-make p.meta! list-make p.owned! list-make p.macros!
        0 p.removed!
        1 cpush-int
    end
end

# Its definitions seen or not, as it is active or not.
[* | pack:Pack] -> [*]
word lang-show
    Pack.owned@ 0
    let l:CtList i in
        while i l.count@ < do
            l i list-at Value.payload@ str-text reselect
            1 i+!
        end
    end
end

[*, wa:ptr, wn:int | bool] -> [*]
word b-lang-set-active
    rw-init
    let wa wn on in
        wa wn cpop-pack
        let p:Pack in
            p.active@ on == if
                0 cpush-int ret
            end
            rw-hook-changed
            on p.active!
            p lang-show
            1 cpush-int
        end
    end
end

# ct-lang-register-word / -macro: the pack owns the
# definition seen of the name.
[*, wa:ptr, wn:int | macro:bool] -> [*]
word b-lang-adopt
    rw-init
    let wa wn mac in
        wa wn "resource name" cpop-name-over-pack
        let nm p:Pack in
            nm str-text find-name
            let e in
                e 0 == if
                    0 cpush-int ret
                end
                e Entry.kind@ 5 == e Entry.flags@ 2 band 0 != or mac != if
                    0 cpush-int ret
                end
                e own-of @ if
                    0 cpush-int ret
                end
                rw-hook-changed
                # (its events: its owner changed)
                "definition.candidates.changed" ev-wanted? "definition.selection.changed" ev-wanted? or if
                    e def-record
                else
                    0
                end
                nm str-text find-name
                let before prev in
                nm str-text p owned-entry
                dup if
                    own-of -1 !
                else
                    drop
                end
                e own-of p !
                p.owned@ nm str-text list-index-text 0 < if
                    p.owned@ 1 nm list-push
                    p.macros@ 0 mac list-push
                end
                p.active@ not if
                    nm str-text reselect
                end
                before if
                    e before e def-record prev nm str-text find-name update-events
                end
                end
                1 cpush-int
            end
        end
    end
end

# i, or -1: the string's index in a list of strings.
[*, list:CtList, addr:ptr | n:int] -> [* | i:int]
word list-index-text
    0
    let l:CtList a n i in
        while i l.count@ < do
            l i list-at Value.payload@ str-text a n s= if
                i ret
            end
            1 i+!
        end
        -1
    end
end

[*] -> [*]
word b-hook-add
    rw-init
    "ct-lang-add-token-hook" "handler name" cpop-name-over-pack
    hk-tab hk-n @ Hook.[]
    let h p k:Hook in
        rw-hook-changed
        hk-n hk-n @ 1 + !
        hk-next hk-next @ 1 + !
        hk-next @ k.id! p k.pack! h k.handler! 0 k.priority! 1 k.enabled! 0 k.removed! 0 k.words! 0 k.mask!
        10 hk-next @ cpush
    end
end

# hook, or 0.
[* | id:int] -> [* | hook:Hook]
word hook-by-id
    0
    let id i in
        while i hk-n @ < do
            hk-tab i Hook.[]
            let k:Hook in
                k.id@ id == k.removed@ 0 == and k.pack@ Pack.removed@ 0 == and if
                    k ret
                end
            end
            1 i+!
        end
        0
    end
end

# hook, or 0.
[*, wa:ptr | wn:int] -> [* | hook:Hook]
word cpop-hook
    cpop
    let wa wn k v in
        k 10 != if
            ct-tb-n @
            let s in
                "[language-pack-handle-invalid] " tb-append
                wa wn tb-append " expects a TokenHookHandle, got " tb-append k kind-text tb-append
                s tb-take str-text rw-error
            end
        end
        v hook-by-id
    end
end

[*] -> [*]
word b-hook-remove
    rw-init
    "ct-lang-remove-token-hook" cpop-hook
    dup 0 == if
        drop 0 cpush-int ret
    end
    rw-hook-changed
    1 Hook.removed!
    1 cpush-int
end

# ct-lang-set-token-hook-<prop>.
[*, addr:ptr | n:int] -> [*]
word b-hook-set
    rw-init
    let pa pn in
        cpop
        pa pn "priority" s= if
            "ct-lang-set-token-hook-priority"
        else
            "ct-lang-set-token-hook-enabled"
        end
        cpop-hook
        let vk vv k:Hook in
            vk 0 != if
                pa pn "priority" s= if
                    vk vv "[language-pack-invalid] ct-lang-set-token-hook-priority: priority must be an integer" 1 type-fail
                end
                vk vv "[language-pack-invalid] ct-lang-set-token-hook-enabled: enabled must be an integer or boolean" 0 type-fail
            end
            k if
                rw-hook-changed
                pa pn "priority" s= if
                    vv k.priority!
                else
                    vv 0 != k.enabled!
                end
            end
            k 0 != cpush-int
        end
    end
end

# The bit of a text in a hook's mask: most tokens have none of its words'.
[*, addr:ptr | n:int] -> [* | mask:int]
word hook-bit over u8@ + 63 band swap drop 1 swap shl end

# ct-lang-set-token-hook-words: the tokens the hook runs on (popped: a list of
# strings, or nil for all).
[*] -> [*]
word b-hook-words
    rw-init
    cpop
    "ct-lang-set-token-hook-words" cpop-hook
    let vk v k:Hook in
        vk 7 == if 0 v! 1 else vk 2 == end
        dup if drop 1
            v if
                v as CtList let l:CtList in
                    l.count@ for i in l i list-at Value.kind@ 1 != if drop 0 end end
                end
            end
        end
        not if vk v "[language-pack-invalid] ct-lang-set-token-hook-words: words must be a list of strings, or nil" 1 type-fail end
        k if
            rw-hook-changed
            v if 2 v deep-copy nip v! end
            v k.words!
            0
            v if v as CtList let l:CtList in l.count@ for i in l i list-at Value.payload@ str-text dup if hook-bit bor else 2drop end end end end
            k.mask!
        end
        k 0 != cpush-int
    end
end

# ct-parser-top-code [*] -> [* | names:any]: from now on code outside of
# definitions is read as the library's eval reads it, each piece a word; the
# names of those there are, in the order of the text.
[*] -> [*]
word b-top-code
    list-make
    let l:CtList in
        top-eval @ 0 == if
            top-list @ 0 == if "top-list" grow-table top-list swap ! end
            top-cnt 0 ! top-eval 3 !
        end
        # (an eval and the REPL run theirs themselves)
        top-eval @ 3 == if
            top-cnt @ for i in
                top-list @ i 8 * + @ as Entry let e:Entry in l 1 e.name@ e.name_len@ ct-str list-push end
            end
        end
        2 l cpush
    end
end

# Whether the hook runs on that token.
[*, k:Hook, a:ptr | n:int] -> [* | bool]
word hook-wants?
    let k:Hook a n in
        k.words@ 0 == if 1 ret end
        a n hook-bit k.mask@ band 0 == if 0 ret end
        k.words@ let l:CtList in
            l.count@ for i in l i list-at Value.payload@ str-text a n s= if 1 ret end end
        end
        0
    end
end

# A token hook would run.
[*] -> [* | bool]
word hooks-live?
    tok-hook @ if
        1 ret
    end
    0
    let i in
        while i hk-n @ < do
            hk-tab i Hook.[]
            let k:Hook in
                k.removed@ 0 == k.enabled@ and if
                    k.pack@ pack-active? if
                        1 ret
                    end
                end
            end
            1 i+!
        end
    end
    0
end

# Hook a runs before hook b.
[*, a:Hook | b:Hook] -> [* | bool]
word hook-before?
    let a:Hook b:Hook in
        a.priority@ b.priority@ != if
            a.priority@ b.priority@ > ret
        end
        a.id@ b.id@ >
    end
end

# The word called at compile time, its code still being made (its body
# read again).
[* | entry:Entry] -> [* | bool]
word code-pending?
    dup Entry.ct@ dup if CtBody.code@ 0 == else drop drop 0 ret end
    not if drop 0 ret end
    cs-n @
    let e i in
        while i 0 > do
            -1 i+!
            i 8 * ct-cstack + @ e == if 1 ret end
        end
        0
    end
end

# The definition of the name a hook runs (0: none): not one still read
# (its body not ended) or whose body is being compiled (the hooks run on
# it again), the one before it then, whose definitions are compiled as they
# are read.
[*, addr:ptr | n:int] -> [* | entry:Entry]
word hook-target
    find-name
    dup 0 != and-if dup Entry.ct@ dup if CtBody.until@ 0 == else drop 0 end over code-pending? or end if
        dup Entry.next@
        let e p:Entry in
            while p 0 != do
                p.name@ p.name_len@ e Entry.name@ e Entry.name_len@ s= p own-of @ -1 != and if
                    p ret
                end
                p.next@ p!
            end
            0
        end
    end
end

# A hook runs on the parser's token: of a quotation, its backtick, the
# reader after it.  The reader's place is kept.
[*] -> [*, cur:any, lineno:any, tok-count:any | tok-pc:any]
word hook-enter
    cur @ lineno @ tok-count @ tok-pc @
    tok @ u8@ '`' == tok-len @ 1 > and if bq-tok? if
        tok @ tok-len @ + 1 - bq-close!
        cur tok @ 1 + ! lineno tok-line @ ! tok-count tok-pc @ 1 + !
        tok-len 1 !
    end end
end

# The hook ran, the token the parser's again: a quotation it did not take is
# past the reader once more, or what is left of it when the hook read on.
[*, cur:any, lineno:any, tok-count:any, tok-pc:int | took:bool] -> [* | took:bool]
word hook-leave
    let c l tc pc took in
        tok @ u8@ '`' == tok-len @ 1 > and and-if bq-tok? end took not and if
            cur @ tok @ 1 + == tok-count @ pc 1 + == and if
                pi-look
                cur c ! lineno l ! tok-count tc ! tok-pc pc !
            else
                quote-rest
            end
        end
        took
    end
end

# A hook read on, or put text, after a quotation's backtick, the token, and
# left it to the parser: the quotation is that and what the reader is at up
# to its closing backtick.
[*] -> [*]
word quote-rest
    tok @ tok-line @ lineno @ list-make ct-tb-n @
    let ot ol l0 parts:CtList s in
        '`' tb-byte
        begin
            cur @ lineno @ lexscan @
            let a l ls in
                # (scanned as from an opening backtick before it)
                lexscan 1 ! cur a 1 - ! scan-quotation lexscan ls !
                a 1 - u8@ '\n' == if lineno lineno @ 1 - ! end
                parts 0 ct-tb-n @ s - list-push parts 0 a list-push parts 0 cur @ a - list-push
                a cur @ a - tb-append
                cur @ a > and-if cur @ 1 - u8@ '`' == end if break end
            end
            mdepth @ mfloor @ <= if
                # (none closes it: the error, when no other hook takes it)
                ct-tb-n s ! bq-open 2 ! tok-len 1 ! ret
            end
            pop-input ' ' tb-byte
        again
        s tb-take str-text
        let m n in
            m 1 ot ao-note
            parts.count@ 3 / for i in
                m parts i 3 * list-at val@ nip + parts i 3 * 2 + list-at val@ nip
                parts i 3 * 1 + list-at val@ nip ao-note
            end
            # (its text the input, at the line of what was left)
            lineno @ lineno l0 !
            m m n + push-input
            mdepth @ 0x7fffffffffff band as InputFrame swap InputFrame.line!
        end
        tok-count tok-count @ 1 - !
        token
        tok-line ol !
    end
end

# Before a hook or an immediate word runs in a text read on its own (pl-off): it
# can go back to where it was, to nothing of the text read before, which it can
# only read (log-read).  Its positions are after all of those the text around has
# in the log, which stay as they are.  (0: in no such text.)
[*] -> [* | own:OwnText]
word own-enter
    pl-off @ not if 0 ret end
    OwnText.size ct-alloc
    let o:OwnText in
        pl-top @ dup o.top! tok-count @ max 1 + tok-count @ - dup o.shift!
        tok-count @ + dup o.first! tok-count swap !
        pl-floor @ o.floor! own-text @ o.up! o own-text!
        0 pl-top! pl-off 0 ! ptop-n @ pl-floor! pl-base
        o
    end
end

# After it, with what own-enter gave.
[* | own:OwnText] -> [*]
word own-leave
    let o:OwnText in
        o not if ret end
        pl-top @ if pos-settle end
        # (the tokens it read: read in the text around)
        o.first@
        let q in
            while q tok-count @ < do
                q log-at q o.shift@ - log-at ReadToken.size copy-bytes
                q o.shift@ - log-at 0 ReadToken.cur!
                1 q+!
            end
        end
        tok-count tok-count @ o.shift@ - !
        o.top@ pl-top! o.floor@ pl-floor! o.up@ own-text! pl-off 1 ! pl-invalid
    end
end

# The hook (a word's name) run on the parser's token
# (a quotation's: its backtick); true: it took the token.
[* | name-rec:StrRec] -> [* | bool]
word hook-call
    ct-floor @ ct-sp @ ct-eb-base @ ct-args @ emit-direct @ tok @ tok-len @ tok-line @
    let h ofl osp oeb oargs odir ot otl otline in
        hc-ent @ dup if hc-ent 0 ! else drop h str-text hook-target end
        dup 0 == if
            drop
            ct-tb-n @
            let s in
                "[token-hook-handler-invalid] token hook '" tb-append h str-text tb-append
                "' is not defined (on token '" tb-append tok @ tok-len @ tb-append "')" tb-append
                s tb-take str-text rw-error
            end
        end
        # (a runtime-only one: an error at the token)
        ct-rt-check
        let e in
            emit-direct 1 !
            ct-floor ct-sp @ !
            ct-args 0 !
            ct-eb-base ct-eb-n @ !
            hook-enter
            own-enter >r
            3 tok-value cpush
            # (the expansion frame of the tokens it gives)
            hk-frame @
            xm-want? if
                map-make
                let fr in
                    fr "expansion-frame" 0 1 map-sput
                    fr "kind" 1 "token-hook" ct-str map-sput
                    fr "name" 1 h str-text ct-str map-sput
                    fr "call-site" tok @ tok-len @ any-origin map-sput
                    fr "definition-origin" 7 0 map-sput
                    fr
                end
            else
                0
            end
            hk-frame swap !
            tok-len otl !
            hk-name @ hk-ta @ hk-tn @
            hk-name h ! hk-ta tok @ ! hk-tn otl !
            e ct-call
            r> own-leave
            hk-tn swap ! hk-ta swap ! hk-name swap !
            hk-frame @ swap hk-frame swap !
            let hf in
            ct-sp @ ct-floor @ 16 + != if
                ct-tb-n @
                let s in
                    "[token-hook-handler-invalid] token hook '" tb-append h str-text tb-append
                    "' must have the effect [* | token:any] -> [* | bool]" tb-append
                    s tb-take str-text rw-error
                end
            end
            cpop nip 0 !=
            ct-eb-n @ ct-eb-base @ >
            ct-eb-base @ ct-flush
            # (the text it emitted: its tokens' frame)
            hf and if
                list-make dup 8 hf list-push
                let ch in
                    xm-tk @ 0 == if "xm-tk" grow-table xm-tk swap ! end
                    xm-tk @ xm-tkn @ ToldToken.[]
                    let q:ToldToken in cur @ q.at! src-end @ cur @ - q.len! ch q.frames! end
                    xm-tkn xm-tkn @ 1 + !
                end
            end
            end
            ct-sp osp ! ct-floor ofl ! ct-args oargs ! ct-eb-base oeb !
            emit-direct odir !
            # (the token stays the parser's, when the hook read on)
            tok ot ! tok-len otl ! tok-line otline !
            hook-leave
        end
    end
end

# The active packs' hooks run on the parser's token; true: one
# took it.
[*] -> [* | bool]
word run-hooks
    # (a quotation is its backtick for them)
    hk-sp @ 0 tok @ quote-tok? if 1 else tok-len @ end
    let base n ta tn in
        base 0 == if
            hk-run base!
        end
        0
        let i in
            while i hk-n @ < do
                hk-tab i Hook.[]
                let k:Hook in
                    k.removed@ 0 == k.enabled@ and if
                        k ta tn hook-wants? and-if k.pack@ pack-active? end if
                            n
                            let j in
                                while j 0 > and-if k base j 1 - 8 * + @ hook-before? end do
                                    base j 8 * + base j 1 - 8 * + @ !
                                    -1 j+!
                                end
                                base j 8 * + k !
                            end
                            1 n+!
                        end
                    end
                end
                1 i+!
            end
        end
        # (the ct-parser-set-token-hook one: in the chain by its
        # registration)
        tok-hook @ if
            tg-ent @ 0 == if Hook.size zero-pages tg-ent swap ! end
            tg-ent @
            let k:Hook in
                tg-id @ k.id! tok-hook @ k.handler! 0 k.priority!
                n
                let j in
                    while j 0 > and-if k base j 1 - 8 * + @ hook-before? end do
                        base j 8 * + base j 1 - 8 * + @ !
                        -1 j+!
                    end
                    base j 8 * + k !
                end
                1 n+!
                # (its place, marked for the message of an unknown one)
                0
                let i in
                    while i n < do
                        base i 8 * + @ k == if tg-at i ! end
                        1 i+!
                    end
                end
            end
        else
            tg-at -1 !
        end
        # (the handlers are taken now: hooks may change the packs)
        0
        let i in
            while i n < do
                base i 8 * + dup @ Hook.handler@ !
                1 i+!
            end
        end
        hk-sp base n 8 * + !
        0
        let i in
            while i n < do
                i tg-at @ == if
                    # (the definition it was bound to; one unregistered since:
                    # skipped)
                    tg-bound @ if
                        tg-bound @ own-of @ -1 == if
                            1 i+! continue
                        end
                        hc-ent tg-bound @ !
                    end
                    hc-ent @ 0 == base i 8 * + @ str-text hook-target 0 == and if
                        ct-tb-n @
                        let s in
                            "[token-hook-handler-invalid] unknown token hook '" tb-append
                            base i 8 * + @ str-text tb-append "'" tb-append
                            s tb-take str-text rw-error
                        end
                    end
                end
                base i 8 * + @ hook-call if
                    hk-sp base !
                    1 ret
                end
                1 i+!
            end
        end
        hk-sp base !
        0
    end
end

# ct-lang-list / -list-active.
[* | bool] -> [*]
word b-lang-list
    list-make 0
    let act l i in
        while i lp-n @ < do
            lp-tab i Pack.[]
            let p:Pack in
                p.removed@ 0 == act 0 == p.active@ or and if
                    l p.name@ sorted-insert
                end
            end
            1 i+!
        end
        2 l cpush
    end
end

# Nil, an integer, a string, a list of these or a
# map of strings to these.
[*, kind:int | payload:any] -> [* | bool]
word portable?
    let k v in
        k is? [7 | 0 | 1] if
            1 ret
        end
        k 2 == if
            0
            let i in
                while i v @ < do
                    v i list-at val@ portable? not if
                        0 ret
                    end
                    1 i+!
                end
            end
            1 ret
        end
        k 8 == if
            v as CtMap CtMap.keys@ v as CtMap CtMap.vals@ 0
            let ks:CtList vs i in
                while i ks.count@ < do
                    ks i list-at Value.kind@ 1 != if
                        0 ret
                    end
                    vs i list-at val@ portable? not if
                        0 ret
                    end
                    1 i+!
                end
            end
            1 ret
        end
        0
    end
end

[*] -> [*]
word b-lang-set-meta
    cpop "ct-lang-set-meta" cpop-pack
    let k v p:Pack in
        k 7 == if
            p.meta.addr ev-keep-cell map-make p.meta!
        else
            k 8 == and-if
                k v portable?
            end
            not if
                "ct-lang-set-meta: metadata must be a string-keyed map of portable CT data, or nil" rw-error
            end
            p.meta.addr ev-keep-cell k v deep-copy nip p.meta!
        end
        1 cpush-int
    end
end

[*] -> [*]
word b-lang-get-meta
    "ct-lang-get-meta" "pack name" cpop-pack-name lang-find
    dup 0 == if
        drop 7 0 cpush 0 cpush-int ret
    end
    Pack.meta@ 8 swap deep-copy cpush 1 cpush-int
end

[*] -> [*]
word b-lang-status
    "ct-lang-status" "pack name" cpop-pack-name lang-find
    dup 0 == if
        drop 7 0 cpush 0 cpush-int ret
    end
    map-make list-make hk-sp @ 0
    let p:Pack m hl base n in
        base 0 == if
            hk-run base!
        end
        0
        let i in
            while i hk-n @ < do
                hk-tab i Hook.[]
                let k:Hook in
                    k.removed@ 0 == k.pack@ p == and if
                        n
                        let j in
                            while j 0 > and-if k base j 1 - 8 * + @ hook-before? end do
                                base j 8 * + base j 1 - 8 * + @ !
                                -1 j+!
                            end
                            base j 8 * + k !
                        end
                        1 n+!
                    end
                end
                1 i+!
            end
        end
        0
        let i in
            while i n < do
                base i 8 * + @ map-make
                let k:Hook h in
                    h "handle" 10 k.id@ map-sput
                    h "handler" 1 k.handler@ map-sput
                    h "priority" 0 k.priority@ map-sput
                    h "enabled?" 0 k.enabled@ map-sput
                    h "active?" 0 k.enabled@ p.active@ and 0 != map-sput
                    k.words@ if h "words" 2 k.words@ deep-copy map-sput end
                    hl 8 h list-push
                end
                1 i+!
            end
        end
        list-make list-make 0
        let ws ms i in
            while i p.owned@ CtList.count@ < do
                p.macros@ i list-at Value.payload@ if ms else ws end
                1 p.owned@ i list-at Value.payload@ list-push
                1 i+!
            end
            m "name" 1 p.name@ map-sput
            m "active" 0 p.active@ map-sput
            m "metadata" 8 p.meta@ deep-copy map-sput
            m "token_hooks" 2 hl map-sput
            m "words" 2 ws map-sput
            m "macros" 2 ms map-sput
            m "reader_rewrites" 2 0 p rw-listing map-sput
            m "grammar_rewrites" 2 1 p rw-listing map-sput
        end
        8 m cpush 1 cpush-int
    end
end

[*] -> [*]
word b-res-set-priority
    # (the priority checked first)
    "[language-pack-invalid] ct-lang-set-resource-priority: priority must be an integer" 1 cpop-int-as 0 swap
    "ct-lang-set-resource-priority" "resource name" cpop-name-over-pack
    let k v nm p in
        nm str-text p owned-entry
        let e:Entry in
            e 0 == if
                0 cpush-int ret
            end
            rw-changed
            v e.prio!
            nm str-text reselect
            1 cpush-int
        end
    end
end

[*] -> [*]
word b-res-get-priority
    "ct-lang-get-resource-priority" "resource name" cpop-name-over-pack
    let nm p in
        nm str-text p owned-entry
        dup 0 == if
            drop 7 0 cpush 0 cpush-int ret
        end
        Entry.prio@ cpush-int 1 cpush-int
    end
end

# The pack's resource i given up.
[*, pack:Pack | i:int] -> [*]
word lang-drop-owned
    let p:Pack i in
        p.owned@ i list-at Value.payload@ str-text
        let a n in
            a n p owned-entry
            dup if
                own-of -1 !
            else
                drop
            end
            a n reselect
        end
        p.owned@ i list-delete
        p.macros@ i list-delete
    end
end

[*] -> [*]
word b-res-unregister
    rw-init
    "ct-lang-unregister-resource" "resource name" cpop-name-over-pack
    let nm p:Pack in
        p.owned@ nm str-text list-index-text
        let i in
            i 0 < if
                0 cpush-int ret
            end
            rw-changed
            p i lang-drop-owned
            1 cpush-int
        end
    end
end

[*] -> [*]
word b-lang-remove
    rw-init
    "ct-lang-remove" "pack name" cpop-pack-name lang-find
    dup 0 == if
        drop 0 cpush-int ret
    end
    let p:Pack in
        rw-hook-changed
        while p.owned@ CtList.count@ 0 > do
            p 0 lang-drop-owned
        end
        0
        let st in
            while st 2 < do
                0 0
                let kept i in
                    while i st rw-n @ < do
                        st rw-arr i 8 * + @
                        dup Rule.pack@ p != if
                            st rw-arr kept 8 * + swap !
                            1 kept+!
                        else
                            drop
                            rw-total rw-total @ 1 - !
                        end
                        1 i+!
                    end
                    st rw-n kept !
                end
                1 st+!
            end
        end
        1 p.removed!
        1 cpush-int
    end
end

[*] -> [*]
word b-set-token-hook
    cpop over 1 != or-if dup @ 0 == end if
        over over "[token-hook-handler-invalid] ct-parser-set-token-hook: handler name must be a nonempty string" 1 type-fail
    end
    nip
    let h in
        h str-text find-name
        let e in
            e 0 == if
                ct-tb-n @
                let s in
                    "[token-hook-handler-invalid] ct-parser-set-token-hook: '" tb-append h str-text tb-append
                    "' is not defined; a hook needs a word definition" tb-append
                    s tb-take str-text rw-error
                end
            end
            e Entry.kind@ 5 == e Entry.flags@ 2 band 0 != or if
                ct-tb-n @
                let s in
                    "[token-hook-handler-invalid] ct-parser-set-token-hook: '" tb-append h str-text tb-append
                    "' is a macro, not an ordinary word" tb-append
                    s tb-take str-text rw-error
                end
            end
            # (the definition it names now: a later one of the name is
            # not it) (after the copy kept of the hooks as they were, which
            # has it)
            rw-hook-changed
            tg-bound e !
        end
        tok-hook h !
        # (a registration of its own, after those before it)
        hk-next hk-next @ 1 + ! tg-id hk-next @ !
    end
end

# ---- Running compiled code

# The definition a compile-time call of the entry runs: the one of its
# name seen now (a later one, one of a higher priority, or an earlier one
# when it was unregistered): compile-time code calls by name; a runtime-only
# one is an error.
[* | entry:Entry] -> [* | entry:Entry]
word ct-resolve
    dup Entry.seen@ 0 == if
        dup Entry.name@ over Entry.name_len@ find-name dup if nip else drop end
    end
    ct-rt-check
end

# A runtime-only word run at compile time: an error.
[* | entry:Entry] -> [* | entry:Entry]
word ct-rt-check
    dup Entry.flags@ 2048 band if
        ct-tb-n @
        let e:Entry s in
            "[ct-runtime-only-target] word '" tb-append e.name@ e.name_len@ tb-append
            "' is runtime-only and cannot be executed at compile time" tb-append
            s tb-take str-text fail-tok
        end
    end
end

# A string as a program has it: its address, then its length.
[* | rec:StrRec] -> [*]
word cpush-rtstr
    str-text
    let a n in a cpush-int n cpush-int end
end

[*] -> [* | p:ptr:rax]
inline :asm ct-lsts { lea rax, [rel l2s_vars + 0x4530] } ;      # the list literals compile-time code has open: a block (their
         # count, its room, then where each began on the stack), 0 before one

# The operations from ip on, until a return; a list literal left open in
# them (a ret in it) is closed by none after (each run's are its own).
[*, code:CgCode, fp:ptr | ip:int] -> [*]
word ct-run
    ct-lsts @ if ct-lsts @ OpenLists.count@ else 0 end
    let base in
        ct-run-ops
        ct-lsts @ if ct-lsts @ dup OpenLists.count@ base min OpenLists.count! end
    end
end

# A list literal's [: where its values begin.
[* | sp:ptr] -> [*]
word ct-list-open
    ct-lsts @ 0 == if
        4096 halloc dup 0 OpenLists.count! dup 510 OpenLists.room! ct-lsts swap !
    end
    ct-lsts @ OpenLists.count@ ct-lsts @ OpenLists.room@ >= if
        ct-lsts @ dup OpenLists.room@ 16 * 16 + hrealloc
        dup dup OpenLists.room@ 2 * OpenLists.room!
        ct-lsts swap !
    end
    ct-lsts @ let b:OpenLists in b.count@ swap b.bases![] 1 b.count+! end
end

# A list literal's ]: the values since its [ (integers) in place of a
# list of them, its count then each, mapped as compile-time code's mmap
# is (arr_free gives it back).
[*] -> [*]
word ct-list-close
    ct-lsts @
    let b:OpenLists in
        b dup OpenLists.count@ 1 - OpenLists.count!
        b.count@ b.bases@[]
    end
    ct-sp @ over - 16 / 0 max
    let d n in
        n 1 + 8 * ct-list-map
        let a in
            a n !
            0
            let k in
                while k n < do
                    d k Value.[] val@
                    let vk vv in
                        vk 0 != if
                            "[ct-argument-type] list literal items must be integers" fail
                        end
                        a k 1 + 8 * + vv !
                    end
                    1 k+!
                end
            end
            ct-sp d !
            a cpush-int
        end
    end
end

# Memory for a list literal of compile-time code: an anonymous mapping
# as the code's own (from the heap the C helper sees too).
[* | bytes:int] -> [* | addr:ptr]
word ct-list-map
    let n in
        9 0 n 3 0x22 -1 0 cth-syscall
        not if drop 0 n 3 0x22 -1 0 syscall.mmap end
        dup 0 < if "list literal: mmap failed" fail end
    end
end

# ---- A word that returns twice ----
#
# except.sl's _try_save keeps the native registers it returns with, and
# __try_resume goes back there: a throw, which leaves the words run since.
# Compile-time code's words are run by l2s's own (ct-run-ops, a frame of it
# for each), whose state is not the native code's: an op of its own (35)
# calls a returns-twice :asm word, with a block that keeps l2s's registers
# and the VM's state, on a native stack in the block.  A jump back to that
# stack is where the second return is seen: the state is put back and
# ct-run-ops goes on after the op, the word's result on top (the stack is
# as deep as after the first).  The block is found by the value on top as
# the word was called (_try_save's record): a second call with the same
# takes it over, as a jmp_buf.
# The block (TwBlock) is from hma.sl's heap.

[*] -> [* | any]
inline :asm tw-rec { lea rax, [rel l2s_vars + 0x4ae0]
    sub r12, 8
    mov [r12], rax
} ;   # the block of the returns-twice word being called, or returning
[*] -> [* | any]
inline :asm tw-list { lea rax, [rel l2s_vars + 0x4ae8]
    sub r12, 8
    mov [r12], rax
} ;

# The operation that calls the word from compile-time code.
[* | entry:Entry] -> [* | op:int]
word tw-op
    dup Entry.flags@ 0x1800000000 band 0 == if drop 3 ret end
    dup Entry.flags@ 0x1000000000 band over Entry.asmtext@ and if drop 35 ret end
    # (except.sl's report of an error no try catches: a diagnostic)
    dup Entry.name@ swap Entry.name_len@ fx-source-name "__uncaught" s= if 36 else 3 end
end

# l2s's registers kept in the block, and 0; 1 when tw-run comes back here.
[* | block:TwBlock] -> [* | bool]
:asm tw-set {
    mov rcx, [r12]
    mov rax, [rsp]
    mov [rcx + 40], rax
    lea rax, [rsp + 8]
    mov [rcx + 32], rax
    mov rax, r12
    add rax, 8
    mov [rcx + 48], rax
    mov [rcx + 56], r13
    mov [rcx + 64], rbp
    mov [rcx + 72], rbx
    mov [rcx + 80], r14
    mov [rcx + 88], r15
    mov qword [r12], 0
} ;
returns-twice

# native-run on the block's native stack; the code's second return goes to
# the block's tw-set.
[*, code:any, sp:any, rp:any | block:TwBlock] -> [* | sp:any]
:asm tw-run {
    mov rdi, [r12]
    mov rax, [r12 + 8]
    mov rdx, [r12 + 16]
    mov rcx, [r12 + 24]
    add r12, 32
    push r12
    push r13
    push r14
    push r15
    push rbp
    push rbx
    mov [rdi + 96], rsp
    mov qword [rdi + 16], 0
    lea rsp, [rdi + 8176]
    mov [rsp], rdi
    mov r12, rdx
    mov r13, rax
    call rcx
    mov rdi, [rsp]
    cmp qword [rdi + 16], 0
    jne .again
    mov qword [rdi + 16], 1
    mov rax, r12
    mov rsp, [rdi + 96]
    pop rbx
    pop rbp
    pop r15
    pop r14
    pop r13
    pop r12
    sub r12, 8
    mov [r12], rax
    ret
.again:
    mov [rdi + 24], r12
    mov [rel l2s_vars + 0x4ae0], rdi
    mov r13, [rdi + 56]
    mov rbp, [rdi + 64]
    mov rbx, [rdi + 72]
    mov r14, [rdi + 80]
    mov r15, [rdi + 88]
    mov rsp, [rdi + 32]
    mov r12, [rdi + 48]
    sub r12, 8
    mov qword [r12], 1
    jmp [rdi + 40]
} ;

# The cells kept besides ctx-save's; from the 5th on they say which run of
# compile-time code is under way (0 past the last).
[* | i:int] -> [* | cell:ptr]
word tw-cells
    match
        [0] => ct-bind-n
        [1] => ct-save-n
        [2] => xa-n
        [3] => cx-n
        [4] => ct-args
        [5] => ct-eb-base
        [6] => ev-sb
        [7] => hk-ta
        [8] => emit-src
        [_] => 0
    end
end

# The key's block (made when there is none).
[* | key:int] -> [* | block:TwBlock]
word tw-block
    tw-list @
    let key b:TwBlock in
        while b and-if b.key@ key != end do b.next@ b! end
        b 0 == if
            TwBlock.size halloc b!
            tw-list @ b.next! key b.key! tw-list b !
        end
        b
    end
end

# An op 35 begins: the VM's state kept.
[*, arg:int | ip:int] -> [*, block:TwBlock, loc:any, entry:Entry | block:TwBlock]
word tw-begin
    ct-sp @ ct-floor @ > if ct-sp @ 8 - @ else 0 end tw-block
    let arg ip b:TwBlock in
        ip b.ip!
        ctx-vacant @ if 0 else ctx-cur @ end b.ctx!
        9 for i in i i tw-cells @ b.cells![] end
        ct-lsts @ if ct-lsts @ OpenLists.count@ else 0 end b.lists!
        tr @ if tr @ TimeState.cdepth@ else 0 end b.depth!
        b.vm.addr ctx-save
        b ct-op-loc @
        ct-op-loc arg 32 shr !
        arg 0xffffffff band dict + ct-resolve
        tw-rec b !
        b
    end
end

# The word run, to its first return.
[*, block:TwBlock, loc:any | entry:Entry] -> [*]
word tw-first
    ct-call
    tw-rec 0 !
    ct-op-loc swap !
    ct-sp @ TwBlock.ct_sp!
end

# Its second return (the block in tw-rec): what ran since is left.
[*] -> [* | ip:int]
word tw-again
    ct-vm-lock
    tw-rec @ dup TwBlock.sp@ @
    ctx-vacant @ if 0 else ctx-cur @ end
    let b:TwBlock top from in
        tw-rec 0 !
        4
        while dup 9 < do
            dup tw-cells @ over b.cells@[] != if
                "[ct-uncaught-throw] a throw cannot leave the event handler, hook or immediate word it is in: its try is around the compile-time code that ran it" ct-throw-fail
            end
            1 +
        end
        drop
        b.ctx@ ctx-install
        b.vm.addr ctx-load
        # (the context the throw ran in, a word native code called, is done)
        from 0 != from b.ctx@ != and if from ctx-rec-at - ctx-block-size syscall.munmap drop end
        while cx-n @ 3 b.cells@[] > do
            cx-n cx-n @ 1 - !
            cx-tab @ cx-n @ CtRun.[] ct-exec-end-of
        end
        3 for i in i tw-cells i b.cells@[] ! end
        ct-lsts @ if ct-lsts @ b.lists@ ! end
        tr @ if tr @ b.depth@ TimeState.cdepth! end
        ct-sp b.ct_sp@ !
        ct-sp @ 16 - 0 top val-put
        b.ip@
    end
end

# Compile-time code's thread block (0: no :asm code ran yet), whose cells
# 16, 56 and 12312 are the innermost try, generator and finally part.
[*] -> [* | tls:ptr|0]
word ct-tries-at
    asm-ready @ if "__tls_main" sym-find else 0 end
end

# An error of a throw: at the call that threw, the first on the way out
# not in throw's own file.
[*, msg-addr:ptr | msg-len:int] -> [*]
word ct-throw-fail
    "throw" find-name dup if lw-rec Def.file@ end
    cs-n @
    let f k in
        while k ct-cfloor @ > do
            -1 k+!
            k 8 * ct-cstack + dup @ 0x4000000000000000 band 0 == if 0x2000000 + @ else drop 0 end
            let l in
                l if
                    ct-locs l CtPlace.[] CtPlace.file@ f != if ct-op-loc l ! break end
                end
            end
        end
    end
    fail
end noreturn

# except.sl's __uncaught in compile-time code: its error, on the stack, a
# diagnostic, as a program's report (err_msg's text; a code's, strerror's,
# whose match reads the input's tokens in compile-time code, is l2s's own).
[* | arg:any] -> [*]
word ct-uncaught
    drop
    cpop nip "err_msg" find-name ct-tb-n @
    let err e s in
        "[ct-uncaught-throw] uncaught error: " tb-append
        err -65536 > err 65536 < and if
            err strerror tb-append
            " (" tb-append err tb-dec ")" tb-append
        elif e if
            err cpush-int
            e ct-call
            cpop-cell cpop-int swap tb-append
        end
        s tb-take str-text ct-throw-fail
    end
end noreturn

[* | op:CgOp] -> [*, op:int | arg:int]
inline word op-val dup CgOp.op@ swap CgOp.arg@ end

# The built-ins that code runs most, done where they stand, the values on the stack
# being what they take (integers, but for drop, dup, swap, over and nip); false: nothing
# was done, and the built-in itself runs (with its errors and its other kinds of values).
[* | id:int] -> [* | done:bool]
word ct-short?
    ct-sp @ dup ct-floor @ -
    let id sp room in
        room Value.size < if 0 ret end
        sp Value.size - let b:Value in
            id match
                [1] =>
                    sp ct-rstack >= if 0 ret end
                    b @ sp swap ! b.payload@ sp 8 + swap ! ct-sp sp Value.size + ! 1 ret
                [2] => ct-sp b ! 1 ret
                [33] => b.kind@ if 0 ret end b.payload@ 0 == b.payload! 1 ret
                [_] =>
            end
            room Value.size 2 * < if 0 ret end
            b Value.size - let a:Value in
                id match
                    [3] =>
                        a.kind@ a.payload@ b.kind@ a.kind! b.payload@ a.payload! b.payload! b.kind! 1 ret
                    [4] =>
                        sp ct-rstack >= if 0 ret end
                        sp a.kind@ ! sp 8 + a.payload@ ! ct-sp sp Value.size + ! 1 ret
                    [7] => b.kind@ a.kind! b.payload@ a.payload! ct-sp b ! 1 ret
                    [_] =>
                end
                a.kind@ b.kind@ bor if 0 ret end
                a.payload@ b.payload@
                id match
                    [20] => +
                    [21] => -
                    [22] => *
                    [25] => ==
                    [26] => !=
                    [27] => <
                    [28] => >
                    [29] => <=
                    [30] => >=
                    [31] => 0 != swap 0 != and
                    [32] => bor 0 !=
                    [34] => band
                    [35] => bor
                    [_] => 2drop 0 ret
                end
                a.payload! ct-sp b ! 1
            end
        end
    end
end

# ct-run's operations.
[*, code:CgCode, fp:ptr | ip:int] -> [*]
word ct-run-ops
    let cd:CgCode fp ip in
        begin
            ip cd.ops[] op-val
            1 ip+!
            let op arg in
                op match
                    [1] => arg cpush-int
                    [2] => arg as Value val@ over 1 == ct-rtstr @ and if nip cpush-rtstr else cpush end
                    [3] =>
                        ct-op-loc @
                        let ol in
                            ct-op-loc arg 32 shr !
                            arg 0xffffffff band dict + ct-resolve
                            # (nobody asks for what runs, nor for its time)
                            ct-breaks @ tr @ or ct-exec-wanted? or if ct-call else ct-call-body end
                            ct-op-loc ol !
                        end
                        ct-tail @ if ct-tail 0 ! ret end
                    [4] =>
                        ct-exec-wanted? ct-breaks @ or if
                            arg 0xffff band arg 16 shr builtin-at
                        else
                            arg 0xffff band ct-short? not if arg 0xffff band arg 16 shr builtin-run end
                        end
                    # (a loop's way back gives way to a thread that waits)
                    [5] => ctx-want @ if arg ip < if ctx-give-way end end arg ip!
                    [6] =>
                        arg 32 shr cpop-cond not if
                            arg 0xffffffff band ip!
                            ctx-want @ if ctx-give-way end
                        end
                    [7] => ret
                    [8] =>
                        ct-exec-wanted? if arg 0xffff band ct-enter-events end
                        fp arg ct-with-op
                    [9] =>
                        fp arg 0xffff band Value.[] let cell in
                            ct-exec-wanted? dup if arg ct-wl-event end
                            # (most often it is read next: both at once)
                            ct-breaks @ or not and-if ip cd.ops[] op-val 0xffff band 42 == swap 4 == and end if
                                1 ip+!
                                cell val@ cpush
                            else
                                6 cell cpush
                            end
                        end
                    [10] => ct-args @ arg Value.[] val@ cpush
                    [11] => cd fp ip arg ct-quote-run arg ip+!
                    [15] => ret
                    [16] => cpop-int dup 0 <= if drop arg ip! else dup 0 swap rpush ct-rp @ 16 - for-count swap 1 + ! end
                    [17] => ct-for-next if arg ip! ctx-want @ if ctx-give-way end end
                    [18] => arg m-try not if arg as ClausePat ClausePat.fail@ ip! end
                    [19] => 0 cpop-cond not if m-leave arg as ClausePat ClausePat.fail@ ip! end
                    [20] => save-top ClauseSave.after.addr lex-load
                    [21] => m-leave
                    [22] => ct-op-loc arg ! m-fail
                    [23] => m-default
                    [24] => arg bind-value cpush
                    [25] => arg ct-call-or-builtin ct-tail @ if ct-tail 0 ! ret end
                    [26] => arg as ptr late-run? not if arg ct-late end ct-tail @ if ct-tail 0 ! ret end
                    [27] => ct-exec-wanted? if "__with_leave" ct-exec-begin ct-exec-end end
                    [28] =>
                        ct-exec-wanted? if "CT" ct-exec-begin 1 cpush-int ct-exec-end else 1 cpush-int end
                    [29] => arg dict + macro-run
                    [30] => ct-sp @ ct-list-open
                    [31] =>
                        ct-op-loc @ ct-op-loc arg !
                        ct-list-close
                        ct-op-loc swap !
                    [32] => arg ct-loop-index-at
                    [33] => ct-neg-top
                    [34] => ct-rp ct-rp @ 0 arg - Value.[] !
                    [35] =>
                        # (tw-set comes back a second time when a throw
                        # goes to the place: only the frame's cells hold then)
                        arg ip tw-begin
                        tw-set if 2drop drop tw-again ip! else tw-first end
                    [36] => arg ct-uncaught
                    # (a program's match, see rm-try)
                    [37] => arg ip cd.ops[] CgOp.op@ rm-try not if arg rm-arg as ClausePat ClausePat.fail@ ip! end
                    [38] => 0 cpop-cond not if arg rm-arg as ClausePat ClausePat.fail@ ip! end
                    [39] => arg rm-drop
                    [40] =>
                    [41] => arg rm-drop
                    [42] => arg rm-drop
                    # (--ct-control: a token's place, see cd-at)
                    [43] => fp arg cd-at ip!
                    [44] => ct-getenv
                    [45] => arg ct-spread
                    [_] => "compile-time code: a bad operation" fail-tok
                end
            end
        again
    end
end

# A with: __with_enter_N, then each cell set from the stack (its __wl_0_K,
# swap and !), the last first.
[* | n:int] -> [*]
word ct-enter-events
    let n in
        ct-tb-n @
        let s in
            "__with_enter_" tb-append n tb-dec
            s tb-take str-text ct-exec-begin ct-exec-end
        end
        n for
            r@ 1 - ct-tb-n @
            let k s in
                "__wl_0_" tb-append k tb-dec
                s tb-take str-text ct-exec-begin ct-exec-end
            end
            "!" find-name if "!" ct-exec-begin ct-exec-end end
        end
    end
end

# A local read: __wl_D_K.
[* | arg:int] -> [*]
word ct-wl-event
    let arg in
        ct-tb-n @
        let s in
            "__wl_" tb-append arg 16 shr 0xffff band tb-dec '_' tb-byte arg 32 shr tb-dec
            s tb-take str-text ct-exec-begin ct-exec-end
        end
    end
end

# Values into the locals.
[*, fp:ptr | arg:int] -> [*]
word ct-with-op
    let fp arg in
        arg 0xffff band for
            fp arg 16 shr r@ 1 - + Value.[] cpop val-put
        end
    end
end

# for's count, one less; whether turns are left (else it is
# dropped).
[*] -> [* | bool]
word ct-for-next
    ct-rp @ 8 - dup @ 1 -
    dup 0 > if
        ! 1
    else
        drop drop ct-rp ct-rp @ 16 - ! 0
    end
end

# A value a $( ) gives, or an item of its list: a token, an integer, or a
# string of one word (an error otherwise).
[*, kind:int | payload:any] -> [*]
word unquote-item
    let k v in
        k is? [0 | 3] if ret end
        ct-tb-n @
        let s in
            k 1 == if
                v str-text
                let a n in
                    n 0 == 0
                    let i in
                        while i n < do
                            a i + u8@ c-space? or
                            1 i+!
                        end
                    end
                    not if ret end
                end
                "[syntax-splice-invalid] an unquoted string must be one non-empty word, got " tb-append
                k v py-repr
            else
                "[syntax-splice-invalid] cannot unquote a " tb-append
                k 4 == k 9 >= or if k py-type else k kind-text end tb-append
                "; use a Token, Syntax, string, integer, or a list of them" tb-append
            end
            s tb-take str-text fail
        end
    end
end

# A $( )'s value checked: text written against it (the prefix and suffix)
# needs one token, and each of its tokens is a token, an integer or a one-word
# string.
[*, kind:int, payload:any, prefix-addr:ptr, prefix-n:int, suffix-addr:ptr | suffix-n:int] -> [*]
word unquote-check
    let k v pa pn sa sn in
        k 2 == if v @ elif k 4 == if v syntax-tokens @ else 1 end
        let count in
            pn sn or count 1 != and if
                ct-tb-n @
                let s in
                    "[syntax-splice-invalid] '" tb-append pa pn tb-append "$(...)" tb-append sa sn tb-append
                    "' pastes text onto the unquoted value, which needs exactly one token, got " tb-append
                    count tb-dec
                    s tb-take str-text fail
                end
            end
        end
        k 4 == if ret end
        k 2 == if
            v @ for
                v v @ r@ - list-at val@ unquote-item
            end
            ret
        end
        k v unquote-item
    end
end

# A quotation's parts: its Syntax.
[*, code:CgCode, fp:ptr, ip:int | n:int] -> [*]
word ct-quote-run
    ct-tb-n @ o-init ro-save so-obn @
    let cd:CgCode fp ip n ts r0 r1 r2 ob in
        # (the origins of its tokens kept: those of its text's, its
        # arguments' and the values spliced in)
        ro-on 2 ! ro-tb ts ! ro-eb 0 !
        n for
            ip n + r@ - cd.ops[] op-val
            # (the next part: text written against a $( ) value)
            r@ 1 > if ip n + r@ - 1 + cd.ops[] op-val else 0 0 end
            let sk sa nk na in
                sk 12 == if
                    4 sa ro-note
                    sa as StrRec str-text tb-append
                end
                sk 13 == if
                    ct-args @ sa Value.[] val@ ct-render
                end
                sk 14 == if
                    # (the word unquote-begin runs here: its events)
                    ct-exec-wanted? if
                        ct-tb-n @
                        let us in
                            1 tb-byte "unquote-begin" tb-append
                            us tb-take str-text ct-exec-begin ct-exec-end
                        end
                    end
                    ct-sp @ ro-save
                    let d0 q0 q1 q2 in
                        ro-on 0 !
                        cd fp sa 0xffffffff band ct-run
                        q0 q1 q2 ro-restore
                        ct-exec-wanted? if
                            ct-tb-n @
                            let us in
                                1 tb-byte "unquote-end" tb-append
                                us tb-take str-text ct-exec-begin ct-exec-end
                            end
                        end
                        ct-sp @ d0 - 16 /
                        dup 0 != over 1 != and ct-sp @ ct-floor @ == or if
                            sa 32 shr splice-error
                        end
                        drop
                    end
                    cpop
                    # (the text written against it: from the last space before,
                    # to the first after, in the next part)
                    over over ct-tb-n @
                    let qk qv p in
                        while p ts > and-if ct-tb p + 1 - u8@ c-space? not end do -1 p+! end
                        ct-tb p + ct-tb-n @ p -
                        nk 12 == if
                            na as StrRec str-text
                            let a m in
                                0
                                let i in
                                    while i m < and-if a i + u8@ c-space? not end do 1 i+! end
                                    a i
                                end
                            end
                        else
                            0 0
                        end
                        let pa pn xa xn in
                            qk qv pa pn xa xn unquote-check
                        end
                    end
                    # (a value not a token's: at the `$(`)
                    ct-tb-n @ ro-tb @ - ro-eb @ + ct-tb-n @
                    let vk vv at b0 in
                        vk vv ct-render
                        ro-on @ vk 3 != and vk 4 != and if
                            ct-locs sa 32 shr CtPlace.[]
                            dup CtPlace.tok@ splice-open
                            let l:CtPlace o in
                                o l.file@ 0 != and if
                                    # (a token there, of the value's text)
                                    TokenValue.size ct-alloc
                                    let tv:TokenValue in
                                        o tv.place!
                                        ct-tb b0 + ct-tb-n @ b0 - ct-str tv.text!
                                        l.file@ o file-line-of tv.line!
                                        l.file@ tv.file!
                                        o col-of tv.col!
                                        o tv.at!
                                        ct-tb-n @ b0 - tv.len!
                                        0 tv.origin!
                                        at 0 tv 0 ro-add
                                    end
                                end
                            end
                        end
                    end
                end
                sk 16 == if
                    sa as ptr splice-value ct-render
                end
                sk 17 == if
                    sa rep-render
                end
            end
        end
        ts tb-take dup ob ob-take
        r0 r1 r2 ro-restore
        4 swap cpush
    end
end

# ---- :asm words at compile time ----------------------------------------
#
# Their bodies are assembled by nasm (-f bin) where they run, in l2s's
# region: the code from asm-code-base, the labels of the output's data and
# bss (and of the runtime: dstack, rstack, print_buf, persistent, ...) from
# asm-data-base, where they keep their values from one call to the next.

[*] -> [* | p:ptr:rax]
inline :asm asm-code-base { mov rax, [rel l2s_vars + 0x3398] } ;
[*] -> [* | int]
inline word asm-code-size 0x10000000 end
[*] -> [* | p:ptr:rax]
inline :asm asm-data-base { mov rax, [rel l2s_vars + 0x33a0] } ;
[*] -> [* | int]
inline word asm-data-size 0x40000000 end

# Where the text first has the other in it (-1: nowhere).
# (The assembly and the sources are searched so: 16 places at a time for
# the two bytes it starts with, the rest compared where they are.  The 17
# bytes read are the text's: 16 places are left, and the other is 2 or more.)
[*, addr:ptr:rsi, n:int:rcx, sa:any:r8 | sn:any:r9] -> [* | index:int:rax]
:asm text-find {
    mov rdi, rsi
    sub rcx, r9            ; the last place it can be at
    jl .none
    test r9, r9
    jle .found
    movzx edx, byte [r8]
    cmp r9, 2
    jb .scan
    cmp rcx, 15
    jl .scan
    imul edx, edx, 0x01010101
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
    movzx edx, byte [r8 + 1]
    imul edx, edx, 0x01010101
    movd xmm2, edx
    pshufd xmm2, xmm2, 0
.block:
    movdqu xmm0, [rsi]
    movdqu xmm3, [rsi + 1]
    pcmpeqb xmm0, xmm1
    pcmpeqb xmm3, xmm2
    pand xmm0, xmm3
    pmovmskb edx, xmm0
    test edx, edx
    jnz .places
.next_block:
    add rsi, 16
    sub rcx, 16
    cmp rcx, 15
    jge .block
    movzx edx, byte [r8]
    test rcx, rcx
    jns .scan
    jmp .none
.places:
    bsf eax, edx
    add rax, rsi
    mov r10d, 2
.tail:
    cmp r10, r9
    jae .at
    movzx r11d, byte [rax + r10]
    cmp r11b, [r8 + r10]
    jne .not_there
    inc r10
    jmp .tail
.at:
    mov rsi, rax
    jmp .found
.not_there:
    lea eax, [rdx - 1]
    and edx, eax
    jnz .places
    jmp .next_block
.scan:
    cmp [rsi], dl
    jne .next
    mov r10d, 1
.rest:
    cmp r10, r9
    jae .found
    movzx r11d, byte [rsi + r10]
    cmp r11b, [r8 + r10]
    jne .next
    inc r10
    jmp .rest
.next:
    inc rsi
    dec rcx
    jns .scan
.none:
    mov rax, -1
    jmp .done
.found:
    mov rax, rsi
    sub rax, rdi
.done:
}
;

# The text has sa sn in it.
[*, addr:ptr, n:int, sa:ptr | sn:int] -> [* | bool]
word has-text? text-find 0 >= end

# The text copied to dst, a 0 after it (next: past the 0).
[*, dst:ptr, addr:ptr | n:int] -> [* | next:ptr]
word cmd-str
    let d a n in
        a d n copy-bytes
        d n + 0 u8!
        d n + 1 +
    end
end

# The command run by /bin/sh -c (its exit status).
[*, addr:ptr | n:int] -> [* | status:int]
word sh-run
    asm-cmd
    let a n p in
        p a n cmd-str
        dup "/bin/sh" cmd-str
        dup "sh" cmd-str
        dup "-c" cmd-str
        7 + -8 band
        let path sh0 c0 args in
            args sh0 !
            args 8 + c0 !
            args 16 + p !
            args 24 + 0 !
            syscall.fork
            dup 0 == if
                drop
                path args envp syscall.execve drop
                127 syscall.exit
            end
            let pid in
                pid 0 < if
                    -1 ret
                end
                args 32 + dup 0 !
                pid swap 0 0 syscall.wait4 drop
                args 32 + @ 0xffff band
            end
        end
    end
end

# A temporary file's path, ending ".s" (n 0) or ".bin" (1).
[* | n:int] -> [*, addr:ptr | n:int]
word asm-tmp
    asm-cmd 0x40000 +
    let k p in
        p "/tmp/l2s-ct-" cmd-str 1 -
        ct-tb-n @
        let q s in
            syscall.getpid tb-dec
            k if ".bin" else ".s" end tb-append
            q ct-tb s + ct-tb-n @ s - cmd-str drop
            ct-tb-n s !
        end
        0
        let m in
            while p m + u8@ 0 != do
                1 m+!
            end
            p m
        end
    end
end

# The text as nasm's input, assembled to the .bin file;
# flag: assembled.
[*, addr:ptr | n:int] -> [* | bool]
word asm-nasm
    let a n in
        0 asm-tmp drop 0x241 0x180 syscall.open
        dup 0 < if
            drop 0 ret
        end
        let fd in
            a n
            let b m in
                while m 0 > do
                    fd b m syscall.write
                    dup 0 <= if
                        drop fd syscall.close drop 0 ret
                    end
                    let w in
                        w b+! m w - m!
                    end
                end
            end
            fd syscall.close drop
        end
        ct-tb-n @
        let s in
            "nasm -f bin -w-all -o '" tb-append 1 asm-tmp tb-append "' '" tb-append
            0 asm-tmp tb-append "' >/dev/null 2>&1" tb-append
            ct-tb s + ct-tb-n @ s - sh-run
            ct-tb-n s !
        end
        0 asm-tmp drop syscall.unlink drop
        0 ==
    end
end

# The .bin file read to addr (n -1: it cannot be read, or
# it is not less than cap).
[*, addr:ptr | cap:int] -> [* | n:int]
word asm-read
    let d room in
        1 asm-tmp drop 0 0 syscall.open
        dup 0 < if
            drop -1 ret
        end
        0
        let fd got in
            begin
                fd d got + room got - syscall.read
                dup 0 <= if
                    drop break
                end
                got+!
                got room >= if
                    break
                end
            again
            fd syscall.close drop
            1 asm-tmp drop syscall.unlink drop
            got room >= if
                -1 ret
            end
            got
        end
    end
end

# A label placed (0: none).
[*, addr:ptr | n:int] -> [* | address:ptr|0]
word sym-find
    let a n in
        nsyms @ for
            asm-syms nsyms @ r@ - AsmSym.[]
            dup AsmSym.name@ str-text a n s= if
                AsmSym.at@ ret
            end
            drop
        end
        0
    end
end

# A label placed (again: its new place).
[*, addr:ptr, n:int | address:ptr] -> [*]
word sym-add
    sym-gen sym-gen @ 1 + !
    let a n v in
        nsyms @ for
            asm-syms nsyms @ r@ - AsmSym.[]
            dup AsmSym.name@ str-text a n s= if
                dup AsmSym.at.addr ev-keep-cell
                v AsmSym.at! ret
            end
            drop
        end
        asm-syms nsyms @ AsmSym.[]
        dup a n ct-str AsmSym.name!
        v AsmSym.at!
        nsyms nsyms @ 1 + !
    end
end

# The label a line of data starts with (ln 0: none).
[*, addr:ptr | n:int] -> [*, la:any | ln:int]
word line-label
    let a n in
        0
        let i in
            while i n < and-if a i + u8@ is? [' ' | '\t'] end do
                1 i+!
            end
            i
            let st in
                while i n < and-if
                    a i + u8@
                    dup c-alpha? over c-digit? or over '_' == or over '.' == or over '$' == or swap '?' == or
                end do
                    1 i+!
                end
                i st - 0 > i n < and if
                    a i + u8@ ':' == a st + u8@ dup '.' != swap c-digit? not and and if
                        a st + i st - ret
                    end
                end
                0 0
            end
        end
    end
end

# A line of data nasm's flat output does not take.
[*, addr:ptr | n:int] -> [* | bool]
word line-skip?
    let a n in
        while n 0 > and-if a u8@ is? [' ' | '\t'] end do
            1 a+! -1 n+!
        end
        n 7 >= if
            a 7 "global " s= a 7 "extern " s= or if
                1 ret
            end
        end
        n 8 >= if
            a 8 "section " s= ret
        end
        0
    end
end

# The batch's label i.
[* | i:int] -> [*, addr:ptr | n:int]
word batch-label asm-scr swap LabelBatch.names[] text-of end

# The lines of text from start to end, in the batch made in
# the text buffer, their labels after the batch's (LabelBatch, in asm-scr).
[*, start:ptr | end:ptr] -> [*]
word batch-lines
    let p e in
        while p e < do
            p
            let q in
                while q e < and-if q u8@ '\n' != end do
                    1 q+!
                end
                p q p -
                let la ln in
                    la ln line-skip? not if
                        la ln line-label
                        let xa xn in
                            xn if
                                asm-scr let b:LabelBatch in
                                    b.count@ b.names[] dup xa Text.at! xn Text.len!
                                    1 b.count+!
                                end
                            end
                        end
                        la ln tb-append '\n' tb-byte
                    end
                end
                q 1 + p!
            end
        end
    end
end

# An extern line.
[*, addr:ptr | n:int] -> [* | bool]
word line-extern?
    let a n in
        while n 0 > and-if a u8@ is? [' ' | '\t'] end do
            1 a+! -1 n+!
        end
        n 7 >= if
            a 7 "extern " s= ret
        end
        0
    end
end

# "NAME equ $$ + ADDRESS - ORG" for each label placed
# (not those the batch places again, when skip-batch), the text being at
# org: an address NASM can reach rip-relatively.
[*, skip-batch:int | org:any] -> [*]
word put-equs
    let sb org in
        nsyms @ for
            asm-syms nsyms @ r@ - AsmSym.[]
            let y:AsmSym in
                0
                sb if
                    asm-scr @ for
                        asm-scr @ r@ - batch-label y.name@ str-text s= or
                    end
                end
                not if
                    y.name@ str-text tb-append " equ $$ + " tb-append y.at@ tb-dec
                    " - " tb-append org tb-dec '\n' tb-byte
                end
            end
        end
    end
end

# The output's data and bss lines not placed yet, placed in
# compile-time memory by the own assembler (0: it does not take them).
[*] -> [* | bool]
word asm-place-own
    ct-tb-n @
    let s in
        asm-scr 0 LabelBatch.count!
        "section .data\n" tb-append
        ct-data data-done @ + ct-data ct-data-n @ + batch-lines
        "section .bss\n" tb-append
        ct-bss bss-done @ + ct-bss ct-bss-n @ + batch-lines
        oa-resolver @ &ct-data-label-at oa-resolver swap !
        let ores in
            ct-tb s + ct-tb-n @ s - data-next @ data-next @
            asm-data-base asm-data-size + data-next @ - oa-flat
            oa-resolver ores !
        end
        ct-tb-n s !
        dup 0 == if oa-free ret end
        let len in
            asm-scr @ for
                asm-scr @ r@ - batch-label
                2dup 0 0 2swap 0 oa-sym-look
                dup 0 < if drop 2drop else oa-addr as ptr sym-add end
            end
            oa-free
            data-next data-next @ len + 15 + -16 band !
            1
        end
    end
end

# What of the output's texts and of the code made is an earlier eval's (libl2s; 0 in
# the compiler): what compile-time code replaces or clears begins there.
global out-pre-floor
global out-data-floor
global out-bss-floor
global out-jit-floor

# The output's data and bss lines not placed yet, placed in
# compile-time memory (all of them again when compile-time code has
# replaced or cleared them since).
[*] -> [*]
word asm-place
    out-gen @ placed-gen @ != if
        data-done out-data-floor @ ! bss-done out-bss-floor @ ! placed-gen out-gen @ !
        # (code made before has the old places)
        njit out-jit-floor @ !
    end
    ct-data-n @ data-done @ > ct-bss-n @ bss-done @ > or not if
        ret
    end
    asm-place-own if
        data-done ct-data-n @ ! bss-done ct-bss-n @ !
        ret
    end
    ct-tb-n @
    let s in
        asm-scr 0 LabelBatch.count!
        "bits 64\norg " tb-append data-next @ tb-dec '\n' tb-byte
        ct-tb-n @
        let lines in
            ct-data data-done @ + ct-data ct-data-n @ + batch-lines
            ct-bss bss-done @ + ct-bss ct-bss-n @ + batch-lines
            "align 8\n" tb-append
            asm-scr @ for
                "dq " tb-append asm-scr @ r@ - batch-label tb-append '\n' tb-byte
            end
            # (the labels placed before, the lines' own not)
            ct-tb lines + ct-tb-n @ lines - ct-str
            ct-tb-n lines !
            1 data-next @ put-equs
            str-text tb-append
        end
        ct-tb s + ct-tb-n @ s - asm-nasm not if
            "the compile-time output's data or bss cannot be assembled by nasm" fail-tok
        end
        ct-tb-n s !
        data-next @ asm-data-base asm-data-size + data-next @ - asm-read
        dup 0 < if
            "out of memory for the compile-time output's data and bss" fail-tok
        end
        let len in
            asm-scr @ for
                asm-scr @ r@ - batch-label
                data-next @ len + asm-scr @ 8 * - asm-scr @ r@ - 8 * + @
                sym-add
            end
            data-next data-next @ len + 15 + -16 band !
        end
        data-done ct-data-n @ ! bss-done ct-bss-n @ !
    end
end

# The memory mapped and the runtime's labels placed (once).
[*] -> [*]
word asm-init
    asm-ready @ if
        ret
    end
    asm-ready 1 !
    # (their memory is the region's, mapped with it)
    code-next asm-code-base !
    data-next asm-data-base !
    # (what compile-time code writes to stdout goes to stderr: stdout is
    # the assembly's, unless none is written)
    asm-out @ if 1 syscall.dup else -1 end
    dup 0 >= if
        out-fd swap !
        2 1 syscall.dup2 drop
    else
        drop
    end
    # (the runtime's labels, in fresh memory: zeros)
    data-next @
    let d in
        "dstack" d sym-add
        "dstack_top" d 524288 + sym-add
        "rstack" d 524288 + sym-add
        "rstack_top" d 1048576 + sym-add
        "list_capture_sp" d 1048768 + sym-add
        "list_capture_stack" d 1048776 + sym-add
        "l2_tls_on" d 1056968 + sym-add
        "sys_argc" d 1056976 + sym-add
        "sys_argv" d 1056984 + sym-add
        "l2_c_stacks" d 1056992 + sym-add
        # (the main thread's header before it: core.sl's tls)
        "__tls_main" d 1057152 + sym-add
        data-next d 1122688 + !
        d 1056976 + ct-args-cells!
    end
    # (the word pointers' dispatch and the trap of system calls made now,
    # before any code is assembled: making them assembles, which a stub
    # made while another body is being assembled could not)
    ctx-dispatch drop
    cth-init
end

# An :asm body the own assembler does not assemble, checked in its
# compile-time wrapper: an instruction its encoder rejects is an error
# naming it, with the text it assembled (a label it does not know is not:
# the word cannot run at compile time).
[*, addr:ptr, n:int | entry:Entry] -> [*]
word own-check
    let a n e:Entry in
        ct-tb-n @
        let s in
            "_ct_entry:\npush rbx\npush r12\npush r13\npush r14\npush r15\nmov r12, rdi\nmov r13, rsi\nmov r14, rdx\nmov r15, rcx" tb-append
            a a n +
            let p en in
                while p en < do
                    p en line-end
                    let q in
                        p
                        let c in
                            while c q < and-if c u8@ ';' != end do 1 c+! end
                            p c trim-span
                            let ls le in
                                le ls > if
                                    "\n" tb-append
                                    le ls - 3 == and-if ls 3 "ret" s= end if
                                        "jmp _ct_save" tb-append
                                    else
                                        ls le ls - tb-append
                                    end
                                end
                            end
                        end
                        q 1 + p!
                    end
                end
            end
            "\n_ct_save:\nmov [r14], r12\nmov [r15], r13\npop r15\npop r14\npop r13\npop r12\npop rbx\nret" tb-append
            ct-tb s + ct-tb-n @ s -
            let ta tn in
                65536 halloc
                let scr in
                    ta tn 0 scr 65536 oa-flat
                    scr hfree
                end
                0 == oa-why @ 0 != and and-if
                    oa-why @ dup strlen "unknown label " starts_with? oa-why @ dup strlen "extern functions" s= or not
                end
                oa-why @ oa-free
                let bad why in
                    bad if
                        ct-tb-n @
                        let s2 in
                            "[ct-asm-failed] the own assembler failed for word '" tb-append e.name@ e.name_len@ tb-append
                            "': " tb-append why dup strlen tb-append
                            "\n--- asm ---\n" tb-append ta tn tb-append "\n--- end asm ---" tb-append
                            # (raised in the word: on the compile-time stack)
                            cs-n @ 8 * ct-cstack + e !
                            cs-n cs-n @ 1 + !
                            s2 tb-take str-text 0 0 file @ tok-line @ fail-at
                        end
                    end
                end
            end
            ct-tb-n s !
        end
    end
end

# A label's place in compile-time memory (for the own
# assembler); a word's (by its name, or w_ and its name, as `call w_NAME`):
# its pointer's stub, which runs it in the VM.
[*, a:ptr | n:int] -> [*, address:ptr|0 | bool]
word ct-label-at
    2dup sym-find dup if nip nip 1 ret end drop
    let a n in
        n 2 > and-if a 2 "w_" s= end if a 2 + n 2 - else a n end
        find-name
        # (a word's label, as put-name writes it: its name decoded)
        dup 0 == n 2 > and if a 2 "w_" s= if drop a 2 + n 2 - unmangle-find end end
        dup and-if dup Entry.ct@ over Entry.asmtext@ or 0 != end if wp-stub 1 ret end
        drop 0 0
    end
end

# A lowercase hexadecimal digit's value (-1: none).
[* | c:int] -> [* | value:int]
word hex-digit
    dup is? ['0'..'9'] if '0' - ret end
    dup is? ['a'..'f'] if 'a' - 10 + ret end
    drop -1
end

# The word whose label (after w_) is the text, put-mangled's way (_ and
# two hexadecimal digits for a byte; a _ before a leading digit): 0 none.
[*, addr:ptr | n:int] -> [* | entry:Entry]
word unmangle-find
    ct-tb-n @
    let a n s in
        0
        let i in
            while i n < do
                a i + u8@
                dup '_' == i 2 + n < and if
                    a i + 1 + u8@ hex-digit a i + 2 + u8@ hex-digit
                    let hi lo in
                        hi 0 >= lo 0 >= and if
                            drop hi 4 shl lo bor tb-byte 3 i+!
                        else
                            tb-byte 1 i+!
                        end
                    end
                else
                    tb-byte 1 i+!
                end
            end
        end
        ct-tb s + ct-tb-n @ s - find-name
        # (a name starting with a digit: its _ first)
        dup 0 == n 1 > and if a u8@ '_' == if drop a 1 + n 1 - find-name end end
        ct-tb-n s !
    end
end

# A label the compile-time data names: its place, 0 when compile-time
# memory has none (code, the program's own labels).
[*, a:ptr | n:int] -> [*, address:ptr|0 | bool]
word ct-data-label-at
    sym-find 1
end

# The :asm word's code assembled by the own assembler (0: it
# does not take the body).
[* | entry:Entry] -> [* | code:any]
word own-code
    let e:Entry in
        e.asmtext@ str-text
        let a n in
            a n "section " has-text? a n "[abs " has-text? or if
                0 ret
            end
            ct-tb-n @
            let s in
                "default rel\n__l2s_word:\n" tb-append
                a a n + batch-text-ct
                "\n    ret\n" tb-append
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
                    asm-jit njit @ JitCode.[] dup e as int JitCode.key! c JitCode.code!
                    njit njit @ 1 + !
                    c
                end
            end
        end
    end
end

# The start stack in compile-time code.  A program's sys_argv is the arguments
# the kernel gave it, with the environment and the auxiliary vector after them.
# l2s's own are not the program's: compile-time code has l2s's environment and
# no arguments (the REPL's and an eval's code has the session's or the
# program's, see ct-args-cells and libl2s.sl's ev-args).

global ct-env-block     # sys_argv's memory where there are no arguments (0: not made)
global ct-env-room      # how many variables it has room for

# The entry is the standard library's word of that name (or P.NAME, imported
# as P).
[*, entry:Entry, name:ptr | n:int] -> [* | bool]
word std-word?
    let e:Entry w wn in
        e.name@ e.name_len@
        let a n in
            n wn < if 0 ret end
            a n + wn - wn w wn s= not if 0 ret end
            n wn > if a n + wn - 1 - u8@ '.' != if 0 ret end end
        end
        e lw-rec Def.file@ dup if file-stdlib? end
    end
end

# sys_argc 0, and sys_argv no argument, then l2s's environment and an
# auxiliary vector with nothing in it that is looked for.
[*] -> [*]
word ct-env-init
    "sys_argc" sym-find as ptr "sys_argv" sym-find as ptr envp 0
    let ca va env n in
        env if while env n 8 * + @ do 1 n+! end end
        # (the same memory while there is room: what envp gave stays good)
        ct-env-block @ 0 == n ct-env-room @ > or if
            ct-env-block @ dup if hfree else drop end
            n 32 + ct-env-room!
            n 38 + 8 * halloc ct-env-block!
        end
        ct-env-block @
        let b in
            b n 6 + 8 * 0 fill-bytes
            env if env b 8 + n 8 * copy-bytes end
            # (AT_EXECFN; then AT_NULL)
            b n 2 + 8 * + 31 ! b n 3 + 8 * + "\0" drop !
            ca 0 ! va b !
        end
    end
end

# The :asm word, about to be assembled, reads the start stack: what it finds is
# made, and the compile is not cached (it may read all of the environment).
# argc is 0 where there are no arguments, argv and argv@ are errors.
[* | entry:Entry] -> [*]
word ct-start-args
    "sys_argv" sym-find as ptr @
    let e:Entry av in
        av 0 == av ct-env-block @ == or if
            top-eval @ 0 == top-eval @ 3 == or and-if e "argv" std-word? e "argv@" std-word? or end if
                ct-tb-n @
                let s in
                    "[ct-runtime-only-target] '" tb-append e.name@ e.name_len@ tb-append
                    "' at compile time: the program does not run yet and has no arguments (--ct-run-main runs its main, with --ct-argv's)" tb-append
                    s tb-take str-text fail
                end
            end
            av 0 == if ct-env-init end
        end
    end
    bc-fx 1 !
end

# io.sl's getenv as compile-time code runs it: one operation and a return.
[*] -> [* | code:CgCode]
word ct-getenv-code
    CgCode.ops.offset 2 CgOp.size * + dup ct-alloc
    let n c:CgCode in
        c n 0 fill-bytes
        2 c.count! 0 c.ops[] 44 CgOp.op! 1 c.ops[] 7 CgOp.op!
        c
    end
end

# getenv [*, addr:ptr | len:int] -> [*, addr:ptr, len:int | found:bool], or of a string; the variable
# is what the compile depends on.
[*] -> [*]
word ct-getenv
    cpop over 0 == if nip cpop-int swap else cpush cpop-text end
    "sys_argv" asm-ready @ if sym-find dup if @ end else 2drop 0 end
    let a n av in
        a n bc-note-env
        # (l2s's as it is now, the block may be older)
        av and-if av ct-env-block @ != end if av "sys_argc" sym-find as ptr @ 1 + 8 * + else envp end
        dup if a n env_lookup else 0 0 end
        let va vn found in va cpush-int vn cpush-int found cpush-int end
    end
end

# The :asm word's code (made once; 0: it cannot run here), assembled by
# the own assembler (an instruction it rejects is an error, own-check).
[* | entry:Entry] -> [* | code:any]
word asm-code
    let e:Entry in
        njit @ for
            asm-jit njit @ r@ - JitCode.[]
            dup JitCode.key@ e as int == if
                JitCode.code@ ret
            end
            drop
        end
        e.asmtext@ str-text "sys_arg" has-text? if e ct-start-args end
        e bc-asm-note
        e own-code dup if ret end drop
        e.asmtext@ str-text e own-check
        0
    end
end

# The cells of value k are as they were.
[*, vcell:ptr, k:int, top:ptr, snap:ptr | cells:int] -> [* | bool]
word cells-same?
    let vc k top snap ncell in
        vc k 8 * + @
        let c in
            while c vc k 1 + 8 * + @ < do
                top c 1 + 8 * - @ snap ncell 1 - c - 8 * + @ != if
                    0 ret
                end
                1 c+!
            end
        end
        1
    end
end

# ---- The cells an :asm body certainly reads --------------------------------

[* | c:int] -> [* | bool]
word ws? is? [32 | 9] end

# A byte of a register's or label's name.
[* | c:int] -> [* | bool]
word idb?
    let c in
        c is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_']
    end
end

[* | addr:ptr] -> [* | bool]
word r12-at? dup u8@ char_lower 'r' == over 1 + u8@ '1' == and swap 2 + u8@ '2' == and end

[*, addr:ptr | end:ptr] -> [* | addr:ptr]
word skip-ws
    let p e in
        while p e < and-if p u8@ ws? end do 1 p+! end
        p
    end
end

# The bytes, lowercased, are the string.
[*, addr:ptr, n:int, str-addr:ptr | str-n:int] -> [* | bool]
word lc-is?
    let a n sa sn in
        n sn != if 0 ret end
        0
        let i in
            while i n < do
                a i + u8@ char_lower sa i + u8@ != if 0 ret end
                1 i+!
            end
        end
        1
    end
end

# A number as C's strtol reads one of base 0 (next: addr when none).
[*, addr:ptr | end:ptr] -> [*, value:int | next:ptr]
word asm-num
    over 1 0 0
    let p e p0 sign v some in
        p e < if
            p u8@ '-' == if -1 sign! 1 p+! elif p u8@ '+' == if 1 p+! end
        end
        10
        let base in
            p 1 + e < and-if p u8@ '0' == p 1 + u8@ char_lower 'x' == and end if
                16 base! 2 p+!
            else
                p e < and-if p u8@ '0' == end if 8 base! end
            end
            begin
                p e >= if break end
                p u8@ digit-value
                dup base >= if drop break end
                v base * + v! 1 p+! 1 some!
            again
        end
        some if v sign * p else 0 p0 end
    end
end

# A mnemonic after which the code may not go on in a straight line.
[*, addr:ptr | n:int] -> [* | bool]
word asm-stop?
    let a n in
        a n "call" lc-is? a n "ret" lc-is? or a n "loop" lc-is? or
        a n "loope" lc-is? or a n "loopne" lc-is? or a n "syscall" lc-is? or
        a n "int" lc-is? or a n "ud2" lc-is? or a n "hlt" lc-is? or
    end
end

# One line of the body: the deepest [r12+k] it reads, r12's movement.
[*, addr:ptr, end:ptr, moved:int | depth:int] -> [*, moved:int, depth:int | stop:int]
word asm-line
    let a e moved depth in
        a
        let q in
            while q e < and-if q u8@ ';' != end do 1 q+! end
            q e!
        end
        a e skip-ws a!
        while e a > and-if e 1 - u8@ ws? end do -1 e+! end
        a e == if moved depth 0 ret end
        a
        let m in
            while m e < and-if m u8@ ws? not end do 1 m+! end
            e 1 - u8@ ':' == m 1 - u8@ ':' == or a u8@ char_lower 'j' == or
            a m a - asm-stop? or if moved depth 1 ret end
            0 0 a
            let plain indexed b in
                begin
                    while b e < and-if b u8@ '[' != end do 1 b+! end
                    b e >= if break end
                    b
                    let cl in
                        while cl e < and-if cl u8@ ']' != end do 1 cl+! end
                        cl e >= if break end
                        0 b
                        let rw r in
                            while r 3 + cl <= do
                                r r12-at? if
                                    r 1 - u8@ idb? not r 3 + u8@ idb? not and if 1 rw! end
                                end
                                1 r+!
                            end
                            b 1 + e skip-ws
                            let q in
                                q r12-at? if
                                    q 3 + cl skip-ws 0 1
                                    let t off ok in
                                        t u8@ '+' == t u8@ '-' == or if
                                            t u8@ '-' == if -1 else 1 end
                                            1 t+! t cl skip-ws t!
                                            t u8@ dup '0' < swap '9' > or if
                                                drop 0 ok!
                                            else
                                                t cl asm-num
                                                t! * off!
                                                t cl skip-ws t!
                                            end
                                        end
                                        ok t cl == and if
                                            1 plain!
                                            moved off +
                                            dup 0 >= if
                                                8 / 1 +
                                                dup depth > if depth! else drop end
                                            else
                                                drop
                                            end
                                            0 rw!
                                        end
                                    end
                                end
                            end
                            rw if 1 indexed! end
                        end
                    end
                    1 b+!
                again
                indexed plain not and if moved depth 1 ret end
            end
            a m a - "add" lc-is? a m a - "sub" lc-is? or if
                m e skip-ws
                let t in
                    t 3 + e <= and-if t r12-at? end if
                        t 3 + e skip-ws t!
                        t e < and-if t u8@ ',' == end if
                            t 1 + e skip-ws t!
                            t e asm-num
                            let amount nx in
                                nx t != nx e == and if
                                    a u8@ char_lower 'a' == if amount else 0 amount - end
                                    moved + depth 0 ret
                                end
                            end
                        end
                    end
                end
            end
            m e skip-ws
            let ops in
                ops
                let oe in
                    while oe e < and-if oe u8@ ',' != end do 1 oe+! end
                    while oe ops > and-if oe 1 - u8@ ws? end do -1 oe+! end
                    oe ops -
                    let ol in
                        ol 3 == ol 4 == and-if ops 3 + u8@ char_lower is? ['d' | 'w' | 'b'] end or
                        and-if ops r12-at? end
                    end
                end
                0 a
                let any r in
                    while r 3 + e <= do
                        r r12-at? if 1 any! end
                        1 r+!
                    end
                    any
                end
                a m a - "xchg" lc-is? a m a - "push" lc-is? or a m a - "pop" lc-is? or and
                or if moved depth 1 ret end
            end
            moved depth 0
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm asm-need-tab { lea rax, [rel l2s_vars + 0x4378] } ;   # asm-need's results by body (1024 BodyFacts)

# The data stack cells the :asm word's body certainly reads: the deepest
# [r12+k] of its straight-line start, for the check of a compile-time call;
# kept by the body's record (a body given anew is another record).
[* | entry:Entry] -> [* | n:int]
word asm-need
    Entry.asmtext@ dup 0 == if drop 0 ret end
    asm-body-slot BodyFacts.need@
end

# The :asm word's body calls nothing, makes no system call, jumps through
# no register or memory and leaves rsp alone: it cannot call a word back,
# block or switch stacks, so it runs without a native call's bookkeeping (the
# VM's lock let go, its context put back). A word in it that only looks like
# one of those keeps it out (safe).
[* | entry:Entry] -> [* | bool]
word asm-plain?
    Entry.asmtext@ dup 0 == if drop 0 ret end
    asm-body-slot BodyFacts.plain@
end

# The body's slot of asm-need-tab, its results read once.
[* | body:ptr] -> [* | slot:BodyFacts]
word asm-body-slot
    asm-need-tab @ 0 == if
        asm-need-tab 1024 BodyFacts.size * zero-pages !
    end
    asm-need-tab @ over 4 shr 1023 band BodyFacts.[]
    let b slot:BodyFacts in
        slot.body@ b != if
            b asm-need-text slot.need!
            b str-text asm-plain-text slot.plain!
            b slot.body!
        end
        slot
    end
end

[*, addr:ptr | n:int] -> [* | bool]
word asm-plain-text
    let a n in
        a n "call" has-text? a n "syscall" has-text? or a n "sysenter" has-text? or
        a n "rsp" has-text? or a n "esp" has-text? or a n "jmp r" has-text? or
        a n "jmp q" has-text? or a n "jmp [" has-text? or a n "jmp e" has-text? or
        a n "int " has-text? or a n "int3" has-text? or a n "ret" has-text? or
        a n "push" has-text? or a n "pop" has-text? or a n "leave" has-text? or
        a n "enter" has-text? or not
    end
end

[*] -> [* | p:ptr:rax]
inline :asm sym-gen { lea rax, [rel l2s_vars + 0x4380] } ;   # bumped by each sym-add
[*] -> [* | p:StackSyms:rax]
inline :asm stack-syms { lea rax, [rel l2s_vars + 0x4388] } ;   # rt-syms's

# The runtime's stacks' labels' places (kept while no label is placed).
[*] -> [*, dstack:ptr, dstack_top:ptr | rstack_top:ptr]
word rt-syms
    stack-syms
    let c:StackSyms in
        c.gen@ sym-gen @ != if
            "dstack" sym-find c.dstack!
            "dstack_top" sym-find c.dstack_top!
            "rstack_top" sym-find c.rstack_top!
            sym-gen @ c.gen!
        end
        c.dstack@ c.dstack_top@ c.rstack_top@
    end
end

# asm-need's result, read from the body's text.
[* | body:StrRec] -> [* | n:int]
word asm-need-text
    str-text over + 0 0
    let p e moved depth in
        begin
            p e >= if break end
            p
            let ls in
                while p e < and-if p u8@ '\n' != end do 1 p+! end
                ls p moved depth asm-line
                p e < if 1 p+! end
                let mv dp stop in
                    mv moved! dp depth!
                    stop if e p! end
                end
            end
        again
        depth
    end
end

# The :asm word run on the compile-time stack's values, as runtime
# cells (an integer, a string's address and length, nil 0, another value a
# handle), read back: the values below whose cells are as they were keep their
# kinds, the cells from there up are integers or the values their handles
# stand for.
[* | entry:Entry] -> [*]
word asm-run
    let e:Entry in
        e bc-mmap @ == bc-mmap @ 0 != and if bc-mmap-note end
        asm-init asm-place ct-asm-n 1 +!
        e asm-code
        dup 0 == if
            "cannot run at compile time" e.name@ e.name_len@ file @ tok-line @ fail-at
        end
        # (in a word native code called: the native stacks it was called
        # with, its values going on from where the native ones are)
        ctx-native? if
            0 ctx-cur @ dup Ctx.nsp@ swap Ctx.nrsp@
        else
            rt-syms
        end
        ct-sp @ ct-floor @ - 16 /
        # (fewer cells than its start reads: an underflow; a string is two; in
        # a word native code called the native stack goes on below)
        e asm-need
        let nv need in
            need nv > ctx-native? not and if
                nv 0
                let av i in
                    while i nv < do
                        ct-floor @ i Value.[] Value.kind@ 1 == if 1 av+! end
                        1 i+!
                    end
                    av need < if
                        ct-tb-n @
                        let s in
                            "[ct-stack-underflow] stack underflow in '" tb-append e.name@ e.name_len@ tb-append
                            "': needs " tb-append need tb-dec " value(s), has " tb-append nv tb-dec
                            # (raised in the word: on the compile-time stack)
                            cs-n @ 8 * ct-cstack + e !
                            cs-n cs-n @ 1 + !
                            s tb-take str-text fail
                        end
                    end
                end
            end
            nv
        end
        # (a context's own: one suspended in its call keeps them)
        ctx-native? if ctx-cur @ else ctx-outer-rec end 0x1000 + dup 0x40000 +
        let fn lo top rtop values vcell snap in
            values 16000 > if
                "too many values on the compile-time stack for an :asm word" fail-tok
            end
            top 0
            let sp i in
                while i values < do
                    vcell i 8 * + top sp - 8 / !
                    ct-floor @ i Value.[] val@
                    let k v in
                        k 1 == if
                            -16 sp+!
                            sp 8 + v StrRec.size + !
                            sp v StrRec.len@ !
                        else
                            -8 sp+!
                            k 0 == if
                                sp v !
                            else
                                k 7 == if
                                    sp 0 !
                                else
                                    # (a local's or a cell's address as the
                                    # address of its value: the word reads and
                                    # writes the cell)
                                    k 6 == if
                                        sp v Value.payload.addr !
                                    else
                                        sp 0x4c32 48 shl k 32 shl bor v l2s-base @ - 3 shr bor !
                                    end
                                end
                            end
                        end
                    end
                    1 i+!
                end
                vcell values 8 * + top sp - 8 / !
                top sp - 8 /
                let ncell in
                    sp snap ncell 8 * copy-bytes
                    e asm-plain? if
                        fn sp rtop native-run
                    else
                        fn sp rtop ctx-native-call
                    end
                    # (in a word native code called, cells it took from
                    # below the values: the native stack goes on from there)
                    ctx-native? if
                        dup top > if
                            ctx-cur @ swap Ctx.nsp! ct-sp ct-floor @ ! ret
                        end
                    end
                    dup top > over lo < or if
                        "an :asm word at compile time left its data stack" e.name@ e.name_len@ file @ tok-line @ fail-at
                    end
                    top swap - 8 / 0
                    let len keep in
                        while
                            keep values < and-if vcell keep 1 + 8 * + @ len <= end
                            and-if vcell keep top snap ncell cells-same? end
                        do
                            1 keep+!
                        end
                        ct-sp ct-floor @ keep Value.[] !
                        vcell keep 8 * + @
                        let c in
                            while c len < do
                                top c 1 + 8 * - @
                                dup 48 shr 0x4c32 == if
                                    dup 32 shr 0xffff band swap 0xffffffff band 3 shl l2s-base @ + cpush
                                else
                                    cpush-int
                                end
                                1 c+!
                            end
                        end
                    end
                end
            end
        end
    end
end

# A fault (a bad address, the native stack overflowing) in compile-time
# code reported as an error.
[*] -> [*]
word on-fault
    ecap-end
    fault-addr @ l2s-base @ - guard-table
    # (the log's own mapping's guard)
    lg-guard-page @ dup if fault-addr @ swap - 4096 u< end if 2drop "lg-buf" end
    dup 0 == if 2drop fault-addr @ gt-guard-name end
    dup if
        let a n in
            2 "l2s: out of room: its table '" syscall.write drop 2 a n syscall.write drop
            2 "' is full\n" syscall.write drop
            2 exit
        end
    end
    drop drop
    ct-calls @ 0 > if
        # (at the compile-time code's op that faulted, with the words
        # running; no events after it)
        events-off 1 ! cx-n 0 ! xa-n 0 !
        "[ct-memory-fault] compile-time code read or wrote memory it may not use (a bad address, or a native stack overflow)"
        fail
    end
    2 "l2s: internal error: a memory fault\n" syscall.write drop
    2 exit
end

# on-fault run on a fault, on a stack of its own.
[*] -> [*]
word fault-init
    fault-word &on-fault !
    asm-scr
    let a:SigStack in fault-stack a.at! 0 a.flags! 0x10000 a.size! a 0 syscall.sigaltstack drop end
    asm-scr
    let a:SigAction in
        # (SA_ONSTACK, SA_RESTORER, SA_SIGINFO: the handler does not
        # return; it is told the address)
        &fault-entry a.handler! 0x0c000004 a.flags! &fault-entry a.restorer! 0 a.mask!
        11 a 0 8 syscall.rt_sigaction drop
        7 a 0 8 syscall.rt_sigaction drop
    end
end

# A limit's report ("error[CODE]: parsing and compile-time code WHAT the
# --CODE (VALUE UNIT)" and the count), in compile-time memory.
[*, code-addr:ptr, code-n:int, what-addr:ptr, what-n:int, value:any, unit-addr:ptr | unit-n:int] -> [*, addr:ptr | n:int]
word ct-limit-text
    let ca cn wa wn v ua un in
        ct-tb-n @
        let s in
            "error[" tb-append ca cn tb-append "]: parsing and compile-time code " tb-append
            wa wn tb-append " the --" tb-append ca cn tb-append " (" tb-append v tb-dec
            " " tb-append ua un tb-append ")\n\n1 error(s) emitted\n" tb-append
            ct-tb-n @ s - dup ct-alloc
            let n a in
                ct-tb s + a n copy-bytes
                ct-tb-n s !
                a n
            end
        end
    end
end

[* | any] -> [* | seconds:int]
word ct-limit-time drop ct-tlim @ dup 0 == if drop 61 end 1 - end

[* | any] -> [* | MB:int]
word ct-limit-memory drop ct-mlim @ dup 0 == if drop 8193 end 1 - end

global ct-timer-id          # the timer, + 1 (0: none yet)

# SIGVTALRM each tenths of 0.1 s of l2s's CPU time (0: none).  A timer of its own:
# setitimer's is the profiler's, in an l2s, or a program with eval, built with --profile.
[* | tenths:int] -> [*]
word ct-timer
    100000000 * 32 ct-alloc
    let ns a:Interval in
        0 a.every_s! ns a.every_ns! 0 a.first_s! ns a.first_ns!
        ct-timer-id@ and-if ct-timer-id@ 1 - 0 a 0 syscall.timer_settime 0 >= end if ret end
        # (a process forked since then has none)
        ns 0 == if ret end
        64 ct-alloc 8 ct-alloc let event id in
            # struct sigevent: the signal, and that it is a signal
            event 64 0 fill-bytes event 8 + 26 !
            id 0 !
            2 event id syscall.timer_create 0 < if ret end
            id @ 1 + ct-timer-id!
            id @ 0 a 0 syscall.timer_settime drop
        end
    end
end

# --ct-time-limit ran out (prof-entry): an error at the op of compile-time
# code running, with the compile-time words running (as on-fault's).
[*] -> [*]
word on-ct-time
    0 ct-timer
    events-off 1 ! cx-n 0 ! xa-n 0 !
    ct-tb-n @
    let s in
        "[ct-time-limit] compile-time code took longer than the --ct-time-limit (" tb-append
        0 ct-limit-time tb-dec " s of CPU time)" tb-append
        ct-tb s + ct-tb-n @ s - fail
    end
end noreturn

# The compile-time memory went past --ct-memory-limit: its report, exit 1.
[*] -> [*]
word ct-memory-hit
    ct-mend 0 !
    ecap-end
    "ct-memory-limit" "needed more memory than" 0 ct-limit-memory "MB" ct-limit-text
    let a n in 2 a n syscall.write drop end
    1 exit
end noreturn

# --ct-time-limit and --ct-memory-limit (60 seconds and 8192 MB unless
# given, 0: none) armed for the compile-time code the parse runs.  The
# time is l2s's CPU time while compile-time code runs, in ticks of 0.1 s
# (prof-entry): the programs it starts and the parse of a text or file it
# compiles (ct-tbase) do not count.
[*] -> [*]
word ct-limits-begin
    0 ct-limit-time
    let t in
        ct-tticks 0 ! ct-tbase 0 !
        t if
            t 10 * ct-tmax swap !
            prof-word &on-ct-time !
            32 ct-alloc
            let a:SigAction in
                # (SA_NODEFER, SA_RESTART, SA_ONSTACK, SA_RESTORER,
                # SA_SIGINFO: on fault-init's stack, a system call it
                # stops goes on)
                &prof-entry a.handler! 0x5c000004 a.flags! &prof-restorer a.restorer! 0 a.mask!
                26 a 0 8 syscall.rt_sigaction drop
            end
            1 ct-timer
        end
    end
    0 ct-limit-memory
    let m in
        m if ct-free @ m 1048576 * + ct-mend swap ! end
    end
end

[*] -> [*]
word ct-limits-end
    0 ct-limit-time if 0 ct-timer end
    ct-mend 0 !
end

# ---- repr: a value as compact JSON (map keys sorted) -----------------------

# n as 4 hexadecimal digits.
[* | n:int] -> [*]
word tb-hex4
    4 for
        dup r@ 1 - 4 * shr 15 band
        dup 10 < if
            '0' +
        else
            87 +
        end
        tb-byte
    end
    drop
end

# A byte below 128 of a JSON string.
[* | c:int] -> [*]
word tb-json-byte
    let c in
        c '"' == if
            "\\\"" tb-append ret
        end
        c '\\' == if
            "\\\\" tb-append ret
        end
        c '\n' == if
            "\\n" tb-append ret
        end
        c '\r' == if
            "\\r" tb-append ret
        end
        c '\t' == if
            "\\t" tb-append ret
        end
        c 8 == if
            "\\b" tb-append ret
        end
        c 12 == if
            "\\f" tb-append ret
        end
        c 32 < if
            "\\u" tb-append c tb-hex4 ret
        end
        c tb-byte
    end
end

# The text as a JSON string (other characters than ASCII as
# \uXXXX, in two halves past U+FFFF).
[*, addr:ptr | n:int] -> [*]
word tb-json
    let a n in
        '"' tb-byte
        0
        let i in
            while i n < do
                a i + u8@
                dup 0x80 < if
                    tb-json-byte
                    1 i+!
                else
                    # (its code point: the lead byte's bits, six of each next)
                    dup 0xe0 < if
                        31 band 2
                    else
                        dup 0xf0 < if
                            15 band 3
                        else
                            7 band 4
                        end
                    end
                    1
                    let cp len j in
                        while j len < and-if i j + n < end do
                            cp 6 shl a i j + + u8@ 63 band bor cp!
                            1 j+!
                        end
                        cp 0x10000 >= if
                            -0x10000 cp+!
                            "\\u" tb-append cp 10 shr 0xd800 + tb-hex4
                            "\\u" tb-append cp 1023 band 0xdc00 + tb-hex4
                        else
                            "\\u" tb-append cp tb-hex4
                        end
                        j i+!
                    end
                end
            end
        end
        '"' tb-byte
    end
end

# The text, made in the text buffer from start, as a JSON string.
[* | start:int] -> [*]
word tb-json-made
    let s in
        s tb-take str-text tb-json
    end
end

# A map key's text (as Python's str shows it).
[*, kind:int | payload:any] -> [* | rec:any]
word key-text
    let k v in
        k 1 == if
            v ret
        end
        ct-tb-n @
        let s in
            k 0 == if
                v tb-dec
            else
                "None" tb-append
            end
            s tb-take
        end
    end
end

[*, kind:int | payload:any] -> [*]
word repr-value
    let k v in
        k 7 == if
            "null" tb-append ret
        end
        k 0 == if
            v tb-dec ret
        end
        k 1 == if
            v str-text tb-json ret
        end
        k 3 == if
            v @ str-text tb-json ret
        end
        k 4 == if
            # (its tokens' lexemes, a space between them: not the text it was
            # read from)
            ct-tb-n @ '`' tb-byte
            v syntax-tokens 0
            let l i in
                while i l @ < do
                    i 0 > if 32 tb-byte end
                    l i list-at val@ lexeme-of tb-append
                    1 i+!
                end
            end
            '`' tb-byte tb-json-made ret
        end
        k is? [9 | 10] if
            ct-tb-n @
            k 9 == if "<RewriteHandle " else "<TokenHookHandle " end tb-append
            v tb-dec '>' tb-byte tb-json-made ret
        end
        k 11 == if
            ct-tb-n @ "<DefinitionHandle " tb-append v def-handle-id tb-dec '>' tb-byte tb-json-made ret
        end
        k 2 == if
            '[' tb-byte
            0
            let i in
                while i v @ < do
                    i if
                        ',' tb-byte
                    end
                    v i list-at val@ repr-value
                    1 i+!
                end
            end
            ']' tb-byte ret
        end
        k 8 == if
            v bc-map-times
            v as CtMap CtMap.keys@ CtList.count@ dup KeyAt.size * ct-alloc 0
            let n ord i in
                # (the keys' texts and indexes, sorted by text)
                while i n < do
                    v as CtMap CtMap.keys@ i list-at val@ key-text
                    i
                    let kt ki in
                        i
                        let j in
                            while j 0 > and-if ord j 1 - KeyAt.[] KeyAt.key@ str-text kt str-text text< not end do
                                ord j KeyAt.[] ord j 1 - KeyAt.[] move-entry
                                -1 j+!
                            end
                            ord j KeyAt.[] kt KeyAt.key!
                            ord j KeyAt.[] ki KeyAt.index!
                        end
                    end
                    1 i+!
                end
                '{' tb-byte
                0 i!
                while i n < do
                    i if
                        ',' tb-byte
                    end
                    ord i KeyAt.[] KeyAt.key@ str-text tb-json ':' tb-byte
                    v as CtMap CtMap.vals@ ord i KeyAt.[] KeyAt.index@ list-at val@ repr-value
                    1 i+!
                end
                '}' tb-byte
            end
            ret
        end
        "null" tb-append
    end
end

# The entry copied.
[*, dst:KeyAt | src:KeyAt] -> [*]
word move-entry
    let d:KeyAt sc:KeyAt in
        sc.key@ d.key! sc.index@ d.index!
    end
end

[*] -> [*]
word b-repr
    ct-tb-n @
    let s in
        cpop repr-value
        1 s tb-take cpush
    end
end

# ---- ct-rng-*: Python's Mersenne Twister -----------------------------------

# a below b, as unsigned numbers.
[*, a:int | b:int] -> [* | bool]
word u-below
    1 63 shl bxor swap 1 63 shl bxor swap <
end

# The state from one 32-bit number.
[* | s:int] -> [*]
word rng-genrand
    mt-state swap !
    1
    let i in
        while i 624 < do
            mt-state i 1 - 8 * + @
            dup 30 shr bxor 1812433253 * i + 0xffffffff band
            mt-state i 8 * + swap !
            1 i+!
        end
    end
    rng-index 624 !
end
wrapping

# The state from an array of 32-bit numbers.
[*, key:ptr | n:int] -> [*]
word rng-by-array
    19650218 rng-genrand
    1 0
    let key len i j in
        624 len max for
            mt-state i 1 - 8 * + @
            dup 30 shr bxor 1664525 * mt-state i 8 * + @ bxor
            key j 8 * + @ + j + 0xffffffff band
            mt-state i 8 * + swap !
            1 i+! 1 j+!
            i 624 >= if
                mt-state mt-state 623 8 * + @ ! 1 i!
            end
            j len >= if
                0 j!
            end
        end
        623 for
            mt-state i 1 - 8 * + @
            dup 30 shr bxor 1566083941 * mt-state i 8 * + @ bxor
            i - 0xffffffff band
            mt-state i 8 * + swap !
            1 i+!
            i 624 >= if
                mt-state mt-state 623 8 * + @ ! 1 i!
            end
        end
        mt-state 0x80000000 !
        rng-index 624 !
    end
end
wrapping

# As Python's random.seed(seed) for 0 <= seed < 2**64.
[* | seed:int] -> [*]
word rng-seed
    asm-scr
    let sd key in
        sd 32 shr 0xffffffff band
        let high in
            key sd 0xffffffff band ! key 8 + high !
            key high if 2 else 1 end rng-by-array
        end
        rng-ready 1 !
    end
end

# The next 32 bits.
[*] -> [* | n:int]
word rng-next
    rng-ready @ not if
        0x1A2B3C4D rng-seed
    end
    rng-index @ 624 >= if
        0
        let i in
            while i 624 < do
                mt-state i 8 * + @ 0x80000000 band
                mt-state i 1 + 624 % 8 * + @ 0x7fffffff band bor
                dup 1 shr swap 1 band if 0x9908b0df else 0 end bxor
                mt-state i 397 + 624 % 8 * + @ bxor
                mt-state i 8 * + swap !
                1 i+!
            end
        end
        rng-index 0 !
    end
    mt-state rng-index @ 8 * + @
    rng-index rng-index @ 1 + !
    dup 11 shr bxor
    dup 7 shl 0x9d2c5680 band bxor
    dup 15 shl 0xefc60000 band bxor
    dup 18 shr bxor
    0xffffffff band
end

# k random bits (1 <= k <= 64).
[* | k:int] -> [* | n:int]
word rng-bits
    dup 32 <= if
        rng-next swap 32 swap - shr ret
    end
    rng-next swap rng-next swap 64 swap - shr 32 shl bor
end

# A random number below n (unsigned, 1 <= n <= 2**63).
[* | n:int] -> [* | m:int]
word rng-below
    0 over
    let n k v in
        while v 0 != do
            1 k+! v 1 shr v!
        end
        k rng-bits
        begin
            dup n u-below if
                ret
            end
            drop k rng-bits
        again
    end
end

[*] -> [*]
word b-rng-int
    "[ct-argument-type] ct-rng-int: bound must be an integer" 0 cpop-int-as
    dup 0 <= if
        ct-tb-n @
        let b s in
            "[ct-argument-invalid] ct-rng-int: bound must be > 0, got " tb-append b tb-dec
            s tb-take str-text fail-tok
        end
    end
    rng-below cpush-int
end

[*] -> [*]
word b-rng-range
    "[ct-argument-type] ct-rng-range: hi must be an integer" 0 cpop-int-as
    "[ct-argument-type] ct-rng-range: lo must be an integer" 0 cpop-int-as
    let hi lo in
        lo hi > if
            "ct-rng-range: lo must be <= hi" fail-tok
        end
        hi lo - 1 +
        dup 0 == over 1 63 shl swap u-below or if
            "ct-rng-range: the range is wider than 2**63 (not supported by the C compiler)" fail-tok
        end
        rng-below lo + cpush-int
    end
end
