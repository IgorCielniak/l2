# -W maybe: a result that may be 0 or an errno (`[key -> ptr|0]`, `[path:str -> Fd|Errno]`)
# used as if it were none.
#
# After l2s_memory.sl's walk of a definition its ops are followed once more, with the same
# stack, return stack and locals.  A site is a result here: one that may be 0 or an errno
# (MB_MAYBE), or another result of that call (MB_BESIDE), whose test says as much.  A
# comparison, a branch or a match that has the value is a test.  What passes it on, stores
# it, prints it or returns it says nothing of it.
#
# What a called word does with it is a guess for now, made from its code: one that asks
# about its input takes such a value (MaybeFact.asked), and so does one not followed yet.
# This changes when every word has its effect written `[...]`: then the effect alone says it,
# `T|0` in an input asks and a plain `T` does not.  may-wants0?, may-wantse? and the first
# test in may-arg are what decides it, and use0, usee, asked and walked are needed for
# nothing then.

# What the sites are.
const MB_MAYBE 4            # a: the op of the call, b: the output
const MB_BESIDE 5
const MB_TAKEN 6            # an input of the word followed: a: its number

# The states of such a site, on the paths that meet here.
const MY_UN 1               # not tested
const MY_THERE 32           # tested
const MY_NONE 64            # tested, and it is 0 or an error
const MY_TOLD 16            # used, which was told

# What an effect says of a word's cells.
struct MaybeFact
    field nin int           # -1: nothing known
    field nout int
    field in0 int           # the inputs written `T|0`, `T|OTHER`, a bit each
    field ine int
    field out0 int          # the outputs
    field oute int
    field kin int*          # the kinds of the inputs and outputs: 60 cells each, or 0
    field coded int         # the inputs and outputs whose name says that they are an error (outputs from bit 30)
    field anew flag         # its effect is of the new form
    field walked flag       # its body was followed: the inputs it uses without a test
    field use0 int          # as an address, or
    field usee int          # as a number; those it asks about
    field asked int
end

global may-on                # -W maybe: 1, =all: 2 (the library's words too), =count: 4 (lines to count with, may-tell)
global may-w                 # this walk is running
global may-telling           # its state is settled: what is found is told
global may-tab               # a MaybeFact of each entry
global may-casts             # a byte an op: the cells an `as` before it names
global may-seen              # a byte a site: told
global may-self              # the MaybeFact of the word followed

#may-errno-name? [*, name | n] -> [* | flag]
word may-errno-name?
    let a n in
        a n "err" s= a n "errno" s= or a n "code" s= or a n "res" s= or a n "rc" s= or a n "status" s= or a n "result" s= or a n "neg_errno" s= or a n "ret" s= or
    end
end

#may-kind [*, item | n] -> [* | id]
# The kind of an effect's item (0: none said).
word may-kind
    2dup ':' index_of_byte let a n i in
        i 0 < if 0 ret end
        a i + 1 + n i - 1 - fx-trim let ka kn in
            kn 0 == if 0 ret end
            ka kn kd-file @ kd-resolve 0 max
        end
    end
end

#may-marks [*, fact:MaybeFact, text | n] -> [*]
# The items of an effect as it is written that have a `|`.
word may-marks
    let f:MaybeFact a n in
        a n '[' index_of_byte 1 + 0 0 let i nth outs in
            i 0 == if ret end
            while i n < do
                a i + u8@ let c in
                    c c-space? if i 1 + i! continue end
                    c '#' == if while i n < if a i + u8@ '\n' != else 0 end do i 1 + i! end continue end
                    c ']' == if ret end
                    c '(' == if
                        # (code: a cell)
                        0 let deep in
                            while i n < do
                                a i + u8@ '(' == if deep 1 + deep! end
                                a i + u8@ ')' == if deep 1 - deep! end
                                i 1 + i!
                                deep 0 == if break end
                            end
                        end
                        nth 1 + nth! continue
                    end
                end
                i while dup n < if a over + u8@ dup c-space? not swap dup ']' != swap '(' != and and else 0 end do 1 + end
                let e in
                    a i + e i - let t tn in
                        e i!
                        t tn "->" s= if 1 outs! 0 nth! continue end
                        t tn "||" s= if ret end
                        t tn "own" s= t tn "tmp" s= or if continue end
                        # (the item before a bracket: `cmp:(...)`)
                        i n < if a i + u8@ '(' == else 0 end if continue end
                        t tn '|' index_of_byte let bar in
                            t bar 0 < if tn else bar end let base bn in
                                ct-tb-n @ let s in
                                    base bn ':' index_of_byte 0 < if ':' tb-byte end base bn tb-append
                                    ct-tb s + ct-tb-n @ s - kd-item-cells ct-tb-n s !
                                    let cells in
                                        bar 0 > nth 60 < and if
                                            1 nth shl t bar + 1 + u8@ '0' == let bit zero in
                                                outs 0 != zero not and if f.oute@ bit bor f.oute!
                                                elif outs if f.out0@ bit bor f.out0!
                                                elif zero if f.in0@ bit bor f.in0!
                                                else f.ine@ bit bor f.ine! end
                                            end
                                        end
                                        nth cells + nth!
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#may-fact [* | entry:Entry] -> [* | fact:MaybeFact]
word may-fact
    let e in
        may-tab @ e entry-no 8 * + let at in
            at @ dup if ret end drop
            MaybeFact.size halloc let f:MaybeFact in
                f MaybeFact.size 0 fill-bytes at f !
                -1 f.nin!
                e mz-read
                fx-ok @ fx-in @ 0 >= and fx-out @ 0 >= and fx-in @ 30 <= and fx-out @ 30 <= and not if f ret end
                fx-in @ f.nin! fx-out @ f.nout!
                120 8 * halloc dup 120 8 * 0 fill-bytes f.kin!
                f.nin@ for i in
                    fx-ina @ fx-inn @ i mz-item let a n in
                        a n may-kind f.kin@ i 8 * + swap !
                        fx-ina @ fx-inn @ i mz-item-name may-errno-name? if f.coded@ 1 i shl bor f.coded! end
                    end
                end
                f.nout@ for i in
                    fx-outa @ fx-outn @ i mz-item let a n in
                        a n may-kind f.kin@ i 60 + 8 * + swap !
                        fx-outa @ fx-outn @ i mz-item-name may-errno-name? if f.coded@ 1 i 30 + shl bor f.coded! end
                    end
                end
                e lw-rec Def.effect@ let w:Effect in
                    w if 1 f.anew! f w.text@ w.text_len@ may-marks end
                end
                f
            end
        end
    end
end

# ---- Values

#may-site? [* | v] -> [* | flag]
# The value is a result that may be none.
word may-site? let v in v mv-mem? if v mv-site mz-kind dup MB_MAYBE == swap MB_TAKEN == or else 0 end end end

#may-beside? [* | v] -> [* | flag]
word may-beside? let v in v mv-mem? if v mv-site mz-kind MB_BESIDE == else 0 end end end

#may-zero? [* | site] -> [* | flag]
# The site's other value is 0, no errno.
word may-zero?
    mz-site @ swap MemSite.[] let r:MemSite in
        # (an input: an address or a number, as it is used)
        r.kind@ MB_TAKEN == if 1 ret end
        mz-ops @ r.a@ LogOp.[] let o:LogOp in
            o.a@ o.n@ fx-entry may-fact MaybeFact.out0@ r.b@ shr 1 band
        end
    end
end

#may-asks [* | v] -> [*]
# The word asks about its input.
word may-asks
    let v in
        v mv-mem? if v mv-site mz-kind MB_TAKEN == else 0 end if
            1 mz-site @ v mv-site MemSite.[] MemSite.a@ shl may-self @ let m:MaybeFact in m.asked@ bor m.asked! end
        end
    end
end

#may-tested [* | v] -> [*]
word may-tested
    let v in
        v mv-mem? v mv-tag MV_NONZERO == or v mv-tag MV_ERR == or not if ret end
        v mv-site let s in
            s mz-kind dup MB_MAYBE == swap MB_TAKEN == or if
                mz-st @ s + u8@ MY_UN band if s MY_THERE mz-state! end
            elif s mz-kind MB_BESIDE == if
                mz-site @ s MemSite.[] MemSite.a@ let call in
                    mz-nsites @ for i in
                        mz-site @ i MemSite.[] let r:MemSite in
                            r.a@ call == r.kind@ MB_MAYBE == and if mz-st @ i + u8@ MY_UN band if i MY_THERE mz-state! end end
                        end
                    end
                end
            end
        end
    end
end

#may-note [*, site, how | what:int] -> [*]
# A use of a value not tested: told, once for each value.
word may-note
    let s how what in
        # (tested on all ways that meet here: `l if l.how@ else 0 end if l ...` knows it)
        mz-st @ s + u8@ let st in st MY_UN band 0 != st MY_THERE MY_TOLD bor MY_NONE bor band MY_NONE == or not if ret end end
        s mz-kind MB_TAKEN == if
            may-telling @ how 8 band 0 == and if
                1 mz-site @ s MemSite.[] MemSite.a@ shl let bit in
                    how 1 band if may-self @ let m:MaybeFact in m.use0@ bit bor m.use0! end end
                    how 4 band if may-self @ let m:MaybeFact in m.usee@ bit bor m.usee! end end
                end
            end
            s MY_TOLD mz-state! ret
        end
        may-telling @ if
            may-seen @ s + u8@ 0 == if
                may-seen @ s + 1 u8!
                s how what mz-st @ s + u8@ may-tell
            end
        end
        how 8 band 0 == if s MY_TOLD mz-state! end
    end
end

#may-tell [*, site, how, what | state] -> [*]
word may-tell
    let s how what st in
        mz-site @ s MemSite.[] let r:MemSite in
            mz-ops @ r.a@ LogOp.[] mz-ops @ mz-pc @ mz-n @ 1 - min LogOp.[] s may-zero? let from:LogOp o:LogOp zero in
                mz-e @ mz-own? not may-on @ 2 band 0 == and if ret end
                # (an effect that is still a comment has no way to say that it returns such a one)
                how 8 band 0 != may-on @ 4 band 0 == and may-self @ MaybeFact.anew@ not and if ret end
                ct-tb-n @ let p in
                    may-on @ 4 band if
                        # (for counting: a line of fields)
                        "MAYBE\t" tb-append
                        st MY_UN == if "A" elif st MY_UN band if "B" elif st MY_NONE == if "C" else "D" end tb-append
                        "\t" tb-append how tb-dec "\t" tb-append
                        zero if "0" else "E" end tb-append "\t" tb-append
                        o.file@ file-abs-path str-text tb-append ":" tb-append o.line@ tb-dec ":" tb-append o.col@ tb-dec "\t" tb-append
                        from.a@ from.n@ fx-source-name tb-append "\t" tb-append from.line@ tb-dec "\t" tb-append
                        how 8 band if "ret" elif o.kind@ 3 == if o.a@ o.n@ fx-source-name else "?" end tb-append
                        "\t" tb-append mz-e @ Entry.name@ mz-e @ Entry.name_len@ fx-source-name tb-append
                        "\t" tb-append may-self @ MaybeFact.anew@ tb-dec "\n" tb-append
                        p tb-take str-text ewrite_buf ret
                    end
                    "`" tb-append from.a@ from.n@ fx-source-name tb-append "`" tb-append
                    from.line@ o.line@ != if " (line " tb-append from.line@ tb-dec ")" tb-append end
                    zero if " may leave 0 (nothing found)" else " may leave an error (a negative number)" end tb-append
                    how 8 band if
                        ", and `" tb-append mz-e @ Entry.name@ mz-e @ Entry.name_len@ fx-source-name tb-append
                        zero if "` returns it: write `T|0` in its effect, or test it before" else "` returns it: write `T|Errno` in its effect, or test it before" end tb-append
                    else
                        " here: test it" tb-append
                        o.kind@ 3 == if " before `" tb-append o.a@ o.n@ fx-source-name tb-append "`" tb-append end
                    end
                    "maybe" p tb-take str-text o.file@ o.line@ o.col@ o.kind@ 3 == if o kw-op-length else 1 end lint-report
                end
            end
        end
    end
end

#may-wipe-in [*, cells, n | site] -> [*]
word may-wipe-in
    let p n s in
        n for i in
            p i 8 * + let q in
                q @ mv-tag dup MV_MEM == over MV_NONZERO == or swap MV_ERR == or if q @ mv-site s == if q 0 ! end end
            end
        end
    end
end

#may-result [*, kind | out] -> [* | v]
# A result of the call at this op, new in each round.
word may-result
    mz-pc @ swap mz-site-of let s in
        mz-stk @ mz-nstk @ s may-wipe-in mz-rs @ mz-nrs @ s may-wipe-in mz-fr @ mz-ncells @ s may-wipe-in
        s MY_UN mz-state!
        s 0 mv-mem
    end
end

# ---- The ops

#may-returned [*] -> [*]
# What the word returns, where its effect says that it is there.
word may-returned
    may-self @ let f:MaybeFact in
        f.nin@ 0 < f.nout@ mz-nstk @ != or if ret end
        f.nout@ for j in
            mz-stk @ j 8 * + @ let v in
                v may-site? if v mv-off 0 == v mv-site mz-kind MB_MAYBE == and else 0 end if
                    f.kin@ j 60 + 8 * + @ v mv-site may-zero? let k zero in
                        zero if k kx-address? f.out0@ j shr 1 band 0 == and
                        else k K-ANY != k K-FLAG != and k kd-ent Kind.error@ 0 == and f.oute@ j shr 1 band 0 == and f.coded@ j 30 + shr 1 band 0 == and end
                        if v mv-site 8 mz-pc @ may-note end
                    end
                end
            end
        end
    end
end

#may-go [* | pc] -> [*]
# The path goes on at op pc, or the word returns.
word may-go dup mz-n @ >= if drop may-returned else mz-go end end

#may-deref [* | v] -> [*]
# The address is read or written.
word may-deref let v in v may-site? if v mv-site 1 mz-pc @ may-note end end end

#may-compare [* | code] -> [*]
word may-compare
    mz-two let code x y in
        # (with a number; with another address it is no test)
        x may-site? y may-site? or let any in
            x may-site? if y mv-mem? not if x may-asks x may-tested end end
            y may-site? if x mv-mem? not if y may-asks y may-tested end end
            x may-beside? if x may-tested end y may-beside? if y may-tested end
            y MV_NUM == x may-site? and if
                x mv-off 0 == if
                    x mv-site mz-kind MB_TAKEN == if MV_SOME mz-push ret end
                    x mv-site may-zero? if
                        code MC_EQ == code MC_LE == or if x mv-site 1 mv-flag mz-push ret end
                        code MC_NE == code MC_GT == or if x mv-site 0 mv-flag mz-push ret end
                    else
                        code MC_LT == if x mv-site 1 mv-flag mz-push ret end
                        code MC_GE == if x mv-site 0 mv-flag mz-push ret end
                    end
                end
            end
            any not x mv-mem? not and y mv-mem? not and if x mz-push y mz-push code mz-compare ret end
            MV_SOME mz-push
        end
    end
end

#may-truth [* | v] -> [* | v']
# The value where only its being 0 counts: a flag, when that tells of it.
word may-truth
    let v in
        v may-asks v may-tested
        v may-site? if v mv-off 0 == v mv-site mz-kind MB_MAYBE == and if v mv-site may-zero? if v mv-site 0 mv-flag ret end end MV_SOME ret end
        v mv-mem? if MV_SOME else v end
    end
end

#may-branch [* | target] -> [*]
word may-branch
    mz-pop may-truth let t v in
        v mv-tag MV_NUM == if
            v MV_NUM == if t if t 1 - may-go end 0 mz-alive! end ret
        end
        t 0 == if ret end
        v mv-tag MV_NONZERO == if v mv-site mz-kind MB_MAYBE == else 0 end if
            v mv-site let s in
                s v 8 band if MY_THERE else MY_NONE end mz-state!
                t 1 - may-go
                s v 8 band if MY_NONE else MY_THERE end mz-state!
                ret
            end
        end
        t 1 - may-go
    end
end

#may-plus [* | code] -> [*]
word may-plus
    let code in
        2 for i in
            i mz-top let v in
                v may-site? if
                    v mv-site mz-kind MB_TAKEN == if
                        # (address + number, or a number: only noted that it may be the last)
                        may-telling @ mz-st @ v mv-site + u8@ MY_UN band 0 != and v mv-off 0 == and if
                            1 mz-site @ v mv-site MemSite.[] MemSite.a@ shl may-self @ let m:MaybeFact in m.usee@ bor m.usee! end
                        end
                    elif v mv-site may-zero? not if v mv-site 4 mz-pc @ may-note end
                end
            end
        end
        0 mz-top 1 mz-top let y x in
            # (a number that a test told of stays no address)
            x may-site? if x mv-site may-zero? else 0 end y may-site? if y mv-site may-zero? else 0 end or
            x mv-mem? y mv-mem? or not or if code mz-plus else mz-two 2drop MV_SOME mz-push end
        end
    end
end

global mz-nin-args

#may-paired? [*, i | v] -> [* | flag]
# The argument after it is another result of the same call: its length.
word may-paired?
    let i v in
        i 1 + mz-nin-args @ >= if 0 ret end
        mz-args @ i 1 + 8 * + @ let w in
            w may-beside? not if 0 ret end
            mz-site @ w mv-site MemSite.[] MemSite.a@ mz-site @ v mv-site MemSite.[] MemSite.a@ ==
        end
    end
end

#may-note-as [*, site, how | what] -> [*]
# may-note of an argument.
word may-note-as let s how what in s s mz-kind MB_TAKEN == if how else 2 end what may-note end end

#may-text? [*, out | fact:MaybeFact] -> [* | flag]
# The address is a text's, whose length is the next result: `0 0` is the empty one.
word may-text?
    let j m:MaybeFact in
        j 1 + m.nout@ < if m.out0@ j shr 1 band 0 != m.kin@ j 61 + 8 * + @ K-INT == and else 0 end
    end
end

#may-wants0? [*, i, kind | fact:MaybeFact] -> [* | flag]
# The word uses its input i as an address without asking whether it is 0.
word may-wants0?
    let i k f:MaybeFact in
        f.in0@ i shr 1 band if 0 ret end
        f.walked@ if f.use0@ i shr 1 band ret end
        k kx-address?
    end
end

#may-wantse? [*, i, kind | fact:MaybeFact] -> [* | flag]
# The word uses its input i as a number that is there.
word may-wantse?
    let i k f:MaybeFact in
        f.ine@ i shr 1 band f.coded@ i shr 1 band or if 0 ret end
        k K-ANY != if k kd-ent Kind.error@ if 0 ret end end
        f.usee@ i shr 1 band if 1 ret end
        f.asked@ i shr 1 band if 0 ret end
        # (code that was not followed: a descriptor and the like, no int)
        k K-ANY != k K-INT != and k kx-address? not and
    end
end

#may-e? [* | entry:Entry] -> [* | flag]
# The word being followed.
word may-e? mz-e @ == end

#may-arg [*, fact:MaybeFact, entry:Entry | i] -> [*]
# The call's argument i, whose input wants what is there.
word may-arg
    let f:MaybeFact e i in
        mz-args @ i 8 * + @ let v in
            v may-site? not if ret end
            f.nin@ i <= if ret end
            f.kin@ i 8 * + @ let k in
                k K-FLAG == if v may-tested ret end
                # (stored: the value a field's word sets)
                i f.nin@ 1 - == if e Entry.name@ e Entry.name_len@ "!" ends_with? if e sw-own? if ret end end end
                v mv-site mz-kind MB_TAKEN == v mv-site may-zero? let taken zero in
                    # (not known: a word that is not followed yet, as this one; see the top)
                    f.walked@ f.anew@ or e Entry.kind@ 1 != e ad-rec or or e may-e? not and not if v may-tested ret end
                    i k f may-wants0? if v mv-site 1 mz-pc @ may-note-as ret end
                    taken zero not or if i k f may-wantse? if v mv-site taken if 4 else 2 end mz-pc @ may-note-as ret end end
                end
                # (a word that takes it so may be the test: `n json_type JSON_ARRAY ==`)
                f.asked@ i shr 1 band if v may-asks end
                v may-tested
            end
        end
    end
end

#may-length? [* | entry:Entry] -> [* | flag]
# A word whose number is a size.
word may-length?
    let e:Entry in
        " memcpy memmove memset memset_bytes memzero memeq memcmp write_buf ewrite_buf streq alloc map_alloc halloc hzalloc blk_alloc hrealloc realloc " let t tn in
            ct-tb-n @ let p in
                " " tb-append e.name@ e.name_len@ fx-source-name tb-append " " tb-append
                t tn ct-tb p + ct-tb-n @ p - has-text? ct-tb-n p !
            end
        end
    end
end

#may-call [*, fact:MemFact | entry:Entry] -> [*]
word may-call
    dup if dup may-fact else 0 end let f:MemFact e m:MaybeFact in
        f.nin@ let n in
            n mz-nin-args!
            mz-nstk @ n - mz-nstk!
            mz-stk @ mz-nstk @ 8 * + mz-args @ n 8 * copy-bytes
            e if
                mz-roots @ e Entry.name@ e Entry.name_len@ fx-source-name smap_get rot drop swap drop e lw-rec Def.file@ own-file? not and
            else 0 end let root in
                # (a field read or set: its struct's address, the first argument)
                e if e sw-own? else 0 end if e Entry.name@ e Entry.name_len@ + 1 - u8@ dup '@' == swap '!' == or else 0 end let field in
                n for i in
                    mz-args @ i 8 * + @ f.ins@ i 8 * + @ let v how in
                        field if i 0 == if v may-deref end
                        elif root if
                            how MU_READ == how MU_WRITE == or if v may-site? if i v may-paired? v mv-site may-zero? and not if v mv-site 1 mz-pc @ may-note end end
                            elif how MU_NONE == if v may-site? if e may-length? if v mv-site 4 mz-pc @ may-note else v may-tested end end end
                        elif m if m e i may-arg end
                        v mv-tag MV_LOCAL == how MU_READ > and if v -1 mz-given end
                    end
                end
                end
            end
        end
        m if m.nout@ f.nout@ == else 0 end if m.out0@ m.oute@ bor else 0 end let bits in
            f.nout@ for j in
                bits if bits j 60 min shr 1 band j m may-text? not and else 0 end if MB_MAYBE j may-result
                elif bits if MB_BESIDE j may-result
                else
                    f.outs@ j MemOut.[] let o:MemOut in
                        o.kind@ MO_INPUT == if mz-args @ o.i@ 8 * + @ let v in v mv-mem? if v o.off@ mv-moved elif o.off@ if 0 else v end end
                        elif o.kind@ MO_SOME == if MV_SOME else 0 end
                    end
                end
                mz-res @ j 8 * + swap !
            end
        end
        f.nout@ for j in mz-res @ j 8 * + @ mz-push end
    end
end

#may-kept [* | v] -> [*]
# A local's address is stored: what is in the local is not known from here on.
word may-kept let x in x mv-tag MV_LOCAL == if x -1 mz-given end end end

#may-word [* | op:LogOp] -> [*]
word may-word
    let o:LogOp in
        o mz-frame-op? if ret end
        o.a@ o.n@ fx-entry let e in
            e if e mz-fact else mz-none @ end let f:MemFact in
                f 0 == if MZ_NEW mz-fail ret end
                f.code@ let code in
                    code if
                        code MC_FETCH == if
                            0 mz-top mv-tag MV_LOCAL == if mz-fetch else mz-pop may-deref 0 mz-push end ret
                        end
                        code MC_STORE == if
                            mz-two let v x in
                                v mv-tag MV_LOCAL == if v mz-cell let p in p 0 == if MZ_FRAME mz-fail else p x ! end end
                                else v may-deref x may-kept end
                            end ret
                        end
                        code mz-moves? if ret end
                        code MC_PLUS == code MC_MINUS == or if code may-plus ret end
                        code MC_EQ >= if code may-compare ret end
                        code MC_NOT == if
                            mz-pop may-truth let v in
                                v mv-tag match [5] => v 8 bxor [1] => v MV_NUM == mv-num [_] => MV_SOME end mz-push
                            end ret
                        end
                    end
                end
                mz-pc @ 1 + mz-n @ < if mz-sdep @ mz-pc @ 1 + 8 * + @ else mz-end @ end mz-nin @ + let left in
                    o.a@ o.n@ fx-noret? f.ends@ or
                    mz-pc @ 1 + mz-n @ < if mz-seen @ mz-pc @ 1 + + u8@ 0 == or end
                    if 0 mz-alive! ret end
                    e if e Entry.flags@ 0x1000000000000 band else 0 end if
                        e fx-read
                        mz-nstk @ left - fx-out @ 0 max + dup 0 < over mz-nstk @ > or if drop MZ_DEPTH mz-fail ret end
                        mz-nstk @ swap - mz-nstk!
                        fx-out @ 0 max for 0 mz-push end ret
                    end
                    f.known@ mz-nstk @ f.nin@ >= and mz-nstk @ f.nin@ - f.nout@ + left == and if f e may-call
                    else f e left mz-unknown-call end
                end
            end
        end
    end
end

#may-match [*, op:LogOp | pc] -> [*]
word may-match
    let o:LogOp pc in
        o.a@ MatchCells.cells@ for mz-pop dup may-asks may-tested end
        o fx-match-empty? if pc 1 + may-go ret end
        pc 1 + let clause in
            begin
                clause may-go
                mz-ops @ mz-n @ clause fx-clause-next let next last in next clause! last if break end end
            again
            o.n@ 1 == if clause may-go end
        end
    end
end

#may-op [* | pc] -> [*]
# mz-op, for this walk.
word may-op
    let pc in
        pc mz-pc! 1 mz-alive!
        mz-inst @ pc 8 * + @ mz-load
        mz-nstk @ mz-nin @ mz-sdep @ pc 8 * + @ + != if MZ_DEPTH mz-fail ret end
        # (`as T`: the writer says that it is there)
        may-casts @ pc + u8@ mz-nstk @ min for i in i mz-top may-tested end
        mz-ops @ pc LogOp.[] mz-tgt @ pc 8 * + @ let o:LogOp t in
            o.kind@ match
                [0 | 6 | 11 | 13] =>
                [1] => o.a@ mv-num mz-push
                [2] => MV_SOME mz-push MV_SOME mz-push
                [3] => o may-word
                [4] => t may-branch
                [5] => t if t 1 - may-go end 0 mz-alive!
                [7] =>
                    mz-pop may-tested
                    t if t may-go end
                    mz-nrs @ MZ_CELLS >= if MZ_BIG mz-fail else mz-rs @ mz-nrs @ 8 * + MV_SOME ! mz-nrs 1 +! end
                [8] =>
                    t if t may-go end
                    mz-nrs @ if mz-nrs -1 +! else MZ_RSTACK mz-fail end
                [9] => may-returned 0 mz-alive!
                [14] =>
                    pc mz-list-start let base in
                        base 0 < if MZ_OP mz-fail ret end
                        while mz-nstk @ base > mz-bad @ not and do mz-pop drop end
                        0 mz-push
                    end
                [10] => o pc may-match 0 mz-alive!
                [15] => mz-nrs @ if mz-nrs -1 +! else MZ_RSTACK mz-fail end
                [12 | 16] => 1 mv-num mz-push
                [_] => MZ_OP mz-fail
            end
        end
        mz-alive @ mz-bad @ not and if pc 1 + may-go end
    end
end

#may-begin [*] -> [*]
word may-begin
    may-on @ 0 == if ret end
    may-tab @ if may-tab @ hfree end
    nwords @ 8 * halloc dup nwords @ 8 * 0 fill-bytes may-tab!
    may-seen @ 0 == if MZ_SITES halloc may-seen! end
end

#may-casts-of [*] -> [*]
# The `as` of the definition's text.
word may-casts-of
    may-casts @ mz-n @ 0 fill-bytes
    mz-ops @ lg-buf - let at in
        at 0 < if ret end
        kd-ntn @ for i in
            kd-nt @ i KindNote.[] let t:KindNote in
                t.pos@ at >= t.pos@ at mz-n @ LogOp.size * + < and t.what@ 3 band 2 == and if
                    may-casts @ t.pos@ at - LogOp.size / + t.kind@ kd-cells 255 min u8!
                end
            end
        end
    end
end

#may-any? [*] -> [* | flag]
# The definition calls a word whose result may be none.
word may-any?
    mz-n @ for i in
        mz-ops @ i LogOp.[] let o:LogOp in
            o.kind@ 3 == if
                o.a@ o.n@ fx-entry dup if may-fact let f:MaybeFact in f.out0@ f.oute@ bor if 1 ret end end else drop end
            end
        end
    end
    0
end

#may-count-line [*, n, what | what-n] -> [*]
# (for counting: how many such results the word has, followed or not)
word may-count-line
    let k a n in
        k 0 == if ret end
        ct-tb-n @ let p in
            "MAYBE\t" tb-append a n tb-append "\t" tb-append k tb-dec "\t" tb-append
            mz-e @ lw-rec let r:Def in r.file@ file-abs-path str-text tb-append ":" tb-append r.line@ tb-dec end "\t" tb-append
            mz-e @ Entry.name@ mz-e @ Entry.name_len@ tb-append "\n" tb-append
            p tb-take str-text ewrite_buf
        end
    end
end

#may-not-walked [*] -> [*]
# A definition the stack check could not follow (mz-not-walked has set what it is).
word may-not-walked
    may-on @ 4 band 0 == if ret end
    0
    mz-n @ for i in
        mz-ops @ i LogOp.[] let o:LogOp in
            o.kind@ 3 == if
                o.a@ o.n@ fx-entry dup if may-fact let f:MaybeFact in f.out0@ f.oute@ bor if 1 + end end else drop end
            end
        end
    end
    "N" may-count-line
end

#may-walk [* | nin] -> [*]
# The definition kd-walk was given, after mz-walk.
word may-walk
    kw-e @ if else drop ret end
    kw-e @ mz-fact let nin f:MemFact in
        f 0 == if ret end
        kw-e @ mz-e! kw-ops @ mz-ops! kw-n @ mz-n! kw-seen @ mz-seen! kw-tgt @ mz-tgt! kw-sdep @ mz-sdep! kw-end @ mz-end!
        nin f.nin@ max mz-nin!
        mz-n @ 0 == mz-nin @ 60 > or if ret end
        kw-e @ may-fact may-self!
        may-self @ MaybeFact.nin@ nin != may-any? not and if ret end
        0 mz-bad! 0 mz-nstk! 0 mz-nrs! 0 mz-nfr! 0 mz-ncells! 0 mz-nsites! 0 may-telling! 1 may-w!
        may-seen @ MZ_SITES 0 fill-bytes
        fx-sp @ fx-bsp @ let base big in
            mz-n @ 1 + mz-take may-casts! may-casts-of
            mz-n @ 1 + 8 * mz-take mz-inst! mz-inst @ mz-n @ 1 + 8 * 0 fill-bytes
            mz-n @ 1 + mz-take mz-pend! mz-pend @ mz-n @ 1 + 0 fill-bytes
            mz-nin @ for i in
                i 60 < if MB_TAKEN i 0 mz-site-of let s in s MY_UN mz-state! s 0 mv-mem mz-push end else 0 mz-push end
            end
            mz-n @ mz-low!
            0 may-go
            0 let steps in
                while mz-low @ mz-n @ < mz-bad @ not and do
                    mz-low @ let pc in
                        pc 1 + mz-low!
                        mz-pend @ pc + u8@ if
                            mz-pend @ pc + 0 u8!
                            pc may-op
                            steps 1 + steps!
                            steps mz-n @ 60 * > if MZ_ROUNDS mz-fail end
                        end
                    end
                end
            end
            mz-bad @ if
                may-on @ 4 band if
                    ct-tb-n @ let p in
                        "MAYBE\tX\t" tb-append mz-bad @ tb-dec "\t" tb-append kw-e @ Entry.name@ kw-e @ Entry.name_len@ tb-append "\n" tb-append
                        p tb-take str-text ewrite_buf
                    end
                end
            else
                1 may-telling!
                mz-n @ for pc in mz-inst @ pc 8 * + @ mz-bad @ not and if pc may-op end end
                0 may-telling!
                may-self @ let m:MaybeFact in m.nin@ mz-nin @ == if 1 m.walked! end end
                may-on @ 4 band if
                    0 mz-nsites @ for i in i mz-kind MB_MAYBE == if 1 + end end "S" may-count-line
                end
            end
            0 may-w!
            fx-sp base ! big fx-big @ max fx-bsp!
        end
    end
end
