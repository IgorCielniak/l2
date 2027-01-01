# -W maybe: a result that may be 0 or an error (`[* | key:any] -> [* | ptr|0]`, `[* | path:str] -> [* | Fd|Err]`)
# used as if it were none.
#
# After l2s_memory.sl's walk of a definition its ops are followed once more, with the same
# stack, return stack and locals.  A site is a result here: one that may be 0 or an error
# (MB_MAYBE), or another result of that call (MB_BESIDE), whose test says as much.  A
# comparison, a branch or a match that has the value is a test.  What passes it on, stores
# it, prints it or returns it says nothing of it.
#
# What a called word does with it its effect says: `T|0` in an input asks and a plain `T` does
# not.  (Of a word whose effect says nothing, a comment, its code is asked: MaybeFact.asked,
# use0, usee and walked.)

# What the sites are (after the numbers of l2s_memory.sl, whose code works on them too).
import lang/short_circuit.sl
const MB_MAYBE 5            # a: the op of the call, b: the output
const MB_BESIDE 6
const MB_TAKEN 7            # an input of the word followed: a: its number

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
    field anew bool         # its effect is of the new form
    field walked bool       # its body was followed: the inputs it uses without a test
    field use0 int          # as an address, or
    field usee int          # as a number; those it asks about
    field asked int
end
global may-w                 # this walk is running
global may-telling           # its state is settled: what is found is told
global may-tab               # a MaybeFact of each entry
global may-hot               # a byte an entry: a result of it may be none (2), or none may (1)
global may-casts             # a byte an op: the cells an `as` before it names
global may-seen              # a byte a site: told
global may-self              # the MaybeFact of the word followed

[*, name:ptr | n:int] -> [* | bool]
word may-errno-name?
    let a n in
        a n "err" s= a n "errno" s= or a n "code" s= or a n "res" s= or a n "rc" s= or a n "status" s= or a n "result" s= or a n "neg_errno" s= or a n "ret" s= or
    end
end

# The kind of an effect's item (0: none said).
[*, item:ptr | n:int] -> [* | id:int]
word may-kind
    2dup ':' index_of_byte let a n i in
        i 0 < if 0 ret end
        a i + 1 + n i - 1 - fx-trim let ka kn in
            kn 0 == if 0 ret end
            ka kn kd-file @ kd-resolve 0 max
        end
    end
end

# Where the types or the code in brackets of an item end (such an item is one cell;
# 0: it has none).
[*, item:ptr | n:int] -> [* | n:int]
word may-brackets-end
    let t n in
        t n '(' index_of_byte 0 < if 0 ret end
        while n 0 > and-if t n + 1 - u8@ ')' != end do -1 n+! end
        n
    end
end

# The items of an effect as it is written that have a `|`.
[*, fact:MaybeFact, text:ptr | n:int] -> [*]
word may-marks
    let f:MaybeFact p n in
        p n + 0 0
        let stop outs nth in
            begin
                p stop ef-next-item let a b kind in
                    b p!
                    kind 3 == if ret end
                    kind 2 == if
                        a 2 "||" s= if ret end
                        1 outs! 0 nth! continue
                    end
                    a b a - may-unmarked let t tn in
                        t tn may-brackets-end let past in
                            t past + tn past - '|' index_of_byte dup 0 >= if past + end let bar in
                                t bar 0 < if tn else bar end let base bn in
                                    ct-tb-n @ let s in
                                        past if 1 else
                                            base bn ':' index_of_byte 0 < if ':' tb-byte end base bn tb-append
                                            ct-tb s + ct-tb-n @ s - kd-item-cells ct-tb-n s !
                                        end
                                        let cells in
                                            bar 0 > nth 60 < and if
                                                1 nth shl t bar + 1 + u8@ '0' == let bit zero in
                                                    outs 0 != zero not and if f.oute@ bit bor f.oute!
                                                    elif outs if f.out0@ bit bor f.out0!
                                                    elif zero if f.in0@ bit bor f.in0!
                                                    else f.ine@ bit bor f.ine! end
                                                end
                                            end
                                            cells nth+!
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            again
        end
    end
end

# An item without its own or tmp.
[*, item:ptr | n:int] -> [*, item:ptr | n:int]
word may-unmarked
    let a n in
        n 4 > and-if a 4 "own " s= a 4 "tmp " s= or end if a 4 + n 4 - fx-trim else a n end
    end
end

# A kind whose values say that something failed.
[* | kind:int] -> [* | bool]
word err-kind? dup K-ANY != and-if dup kd-ent Kind.error@ 0 != end nip end

# Whether the word's last output cell is an error or may be one (`err:Err`, `Fd|Err`), or
# with both the one before it.
[*, entry:Entry | both:bool] -> [* | bool]
word error-out?
    let e both in
        e lw-rec Def.effect@ let w:Effect in
            w 0 == if 0 ret end
            e fx-read
            fx-ok @ fx-out @ 0 > and fx-out @ 60 < and not if 0 ret end
            MaybeFact.size halloc let f:MaybeFact in
                f MaybeFact.size 0 fill-bytes
                f w.text@ w.text_len@ may-marks
                f.oute@ fx-out @ both if 2 else 1 end - 0 max shr 0 !=
                f hfree
                fx-outa @ fx-outn @ fx-out @ 1 - mz-item may-kind err-kind? or
                both and-if fx-out @ 1 > end if fx-outa @ fx-outn @ fx-out @ 2 - mz-item may-kind err-kind? or end
            end
        end
    end
end

[* | entry:Entry] -> [* | fact:MaybeFact]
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
                    w if 1 f.anew! f w.text@ w.text_len@ may-marks
                    else
                        # (a page's, which compile-time code gave)
                        e.name@ e.name_len@ ks-find let r:GivenEffect in r if 1 f.anew! f r.written@ r.written_len@ may-marks end end
                    end
                end
                f
            end
        end
    end
end

# ---- Values

# The value is a result that may be none.
[* | v:int] -> [* | bool]
word may-site? let v in v mv-mem? and-if v mv-site mz-kind dup MB_MAYBE == swap MB_TAKEN == or end end end

[* | v:int] -> [* | bool]
word may-beside? let v in v mv-mem? and-if v mv-site mz-kind MB_BESIDE == end end end

# The site's other value is 0, no errno.
[* | site:int] -> [* | bool]
word may-zero?
    mz-site @ swap MemSite.[] let r:MemSite in
        # (an input: an address or a number, as it is used)
        r.kind@ MB_TAKEN == if 1 ret end
        mz-ents @ r.a@ 8 * + @ may-fact MaybeFact.out0@ r.b@ shr 1 band
    end
end

# The word asks about its input.
[* | v:int] -> [*]
word may-asks
    let v in
        v mv-mem? and-if v mv-site mz-kind MB_TAKEN == end if
            1 mz-site @ v mv-site MemSite.[] MemSite.a@ shl may-self @ let m:MaybeFact in m.asked@ bor m.asked! end
        end
    end
end

[* | v:int] -> [*]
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

# A use of a value not tested: told, once for each value.
[*, site:int, how:int | what:int] -> [*]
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

[*, site:int, how:int, what:int | state:int] -> [*]
word may-tell
    let s how what st in
        mz-site @ s MemSite.[] let r:MemSite in
            mz-ops @ r.a@ LogOp.[] mz-ops @ mz-pc @ mz-n @ 1 - min LogOp.[] s may-zero? let from:LogOp o:LogOp zero in
                mz-e @ mz-own? not may-on @ 2 band 0 == and if ret end
                # (a test that crashes has told it)
                mz-e @ "crash-tells" md-tagged? if ret end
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
                        zero if "` returns it: write `T|0` in its effect, or test it before" else "` returns it: write `T|Err` in its effect, or test it before" end tb-append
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

[*, cells:ptr, n:int | site:int] -> [*]
word may-wipe-in
    let p n s in
        n for i in
            p i 8 * + let q in
                q @ mv-tag dup MV_MEM == over MV_NONZERO == or swap MV_ERR == or if q @ mv-site s == if q 0 ! end end
            end
        end
    end
end

# A result of the call at this op, new in each round.
[*, kind:int | out:int] -> [* | v:int]
word may-result
    mz-pc @ swap mz-site-of let s in
        mz-stk @ mz-nstk @ s may-wipe-in mz-rs @ mz-nrs @ s may-wipe-in mz-fr @ mz-ncells @ s may-wipe-in
        s MY_UN mz-state!
        s 0 mv-mem
    end
end

# ---- The ops

# What the word returns, where its effect says that it is there.
[*] -> [*]
word may-returned
    may-self @ let f:MaybeFact in
        f.nin@ 0 < f.nout@ mz-nstk @ != or if ret end
        f.nout@ for j in
            mz-stk @ j 8 * + @ let v in
                v may-site? and-if v mv-off 0 == v mv-site mz-kind MB_MAYBE == and end if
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

# The path goes on at op pc, or the word returns.
[* | pc:int] -> [*]
word may-go dup mz-n @ >= if drop may-returned else mz-go end end

# The address is read or written.
[* | v:int] -> [*]
word may-deref let v in v may-site? if v mv-site 1 mz-pc @ may-note end end end

[* | code:int] -> [*]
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

# The value where only its being 0 counts: a flag, when that tells of it.
[* | v:int] -> [* | v:int]
word may-truth
    let v in
        v may-asks v may-tested
        v may-site? if v mv-off 0 == v mv-site mz-kind MB_MAYBE == and if v mv-site may-zero? if v mv-site 0 mv-flag ret end end MV_SOME ret end
        v mv-mem? if MV_SOME else v end
    end
end

[* | target:int] -> [*]
word may-branch
    mz-pop may-truth let t v in
        v mv-tag MV_NUM == if
            v MV_NUM == if t if t 1 - may-go end 0 mz-alive! end ret
        end
        t 0 == if ret end
        v mv-tag MV_NONZERO == and-if v mv-site mz-kind MB_MAYBE == end if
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

[* | code:int] -> [*]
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
            x may-site? and-if x mv-site may-zero? end y may-site? and-if y mv-site may-zero? end or
            x mv-mem? y mv-mem? or not or if code mz-plus else mz-two 2drop MV_SOME mz-push end
        end
    end
end

global mz-nin-args

# The argument after it is another result of the same call: its length.
[*, i:int | v:int] -> [* | bool]
word may-paired?
    let i v in
        i 1 + mz-nin-args @ >= if 0 ret end
        mz-args @ i 1 + 8 * + @ let w in
            w may-beside? not if 0 ret end
            mz-site @ w mv-site MemSite.[] MemSite.a@ mz-site @ v mv-site MemSite.[] MemSite.a@ ==
        end
    end
end

# may-note of an argument.
[*, site:int, how:int | what:int] -> [*]
word may-note-as let s how what in s s mz-kind MB_TAKEN == if how else 2 end what may-note end end

# The address is a text's, whose length is the next result: `0 0` is the empty one.
[*, out:int | fact:MaybeFact] -> [* | bool]
word may-text?
    let j m:MaybeFact in
        j 1 + m.nout@ < and-if m.out0@ j shr 1 band 0 != m.kin@ j 61 + 8 * + @ K-INT == and end
    end
end

# The word uses its input i as an address without asking whether it is 0.
[*, i:int, kind:int | fact:MaybeFact] -> [* | bool]
word may-wants0?
    let i k f:MaybeFact in
        f.in0@ i shr 1 band if 0 ret end
        f.walked@ f.anew@ not and if f.use0@ i shr 1 band ret end
        k kx-address?
    end
end

# The word uses its input i as a number that is there.
[*, i:int, kind:int | fact:MaybeFact] -> [* | bool]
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

# The word being followed.
[* | entry:Entry] -> [* | bool]
word may-e? mz-e @ == end

# The call's argument i, whose input wants what is there.
[*, fact:MaybeFact, entry:Entry | i:int] -> [*]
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
                    # (an input `ptr|Err` takes an error, but no 0)
                    i k f may-wants0? and-if zero f.ine@ i shr 1 band not or end if v mv-site 1 mz-pc @ may-note-as ret end
                    taken zero not or if i k f may-wantse? if v mv-site taken if 4 else 2 end mz-pc @ may-note-as ret end end
                end
                # (a word that takes it so may be the test: `n json_type JSON_ARRAY ==`)
                f.asked@ i shr 1 band if v may-asks end
                v may-tested
            end
        end
    end
end

# The word's input i is a size, by its name in the effect.
[*, entry:Entry | i:int] -> [* | bool]
word may-size?
    let e i in
        e mz-read
        fx-ok @ not if 0 ret end
        fx-ina @ fx-inn @ i mz-item-name let a n in
            a n match ["len" | "size" | "bytes" | "count"] => 1 [_] => a n "_len" ends_with? a n "_size" ends_with? or end
        end
    end
end

[*, fact:MemFact | entry:Entry] -> [*]
word may-call
    dup if dup may-fact else 0 end let f:MemFact e m:MaybeFact in
        f.nin@ let n in
            n mz-nin-args!
            mz-nstk @ n - mz-nstk!
            mz-stk @ mz-nstk @ 8 * + mz-args @ n 8 * copy-bytes
            e and-if
                # (it is not followed: its text or its mark says what it does)
                e lw-rec Def.allocator@ and-if 1 end or-if e asm-touch end
            end let root in
                # (a field read or set: its struct's address, the first argument)
                e and-if e sw-own? end and-if e Entry.name@ e Entry.name_len@ + 1 - u8@ dup '@' == swap '!' == or end let field in
                    n for i in
                        mz-args @ i 8 * + @ f.ins@ i 8 * + @ let v how in
                            field if i 0 == if v may-deref end
                            elif root if
                                how MU_READ == how MU_WRITE == or if v may-site? if i v may-paired? v mv-site may-zero? and not if v mv-site 1 mz-pc @ may-note end end
                                elif how MU_NONE == if v may-site? if e i may-size? if v mv-site 4 mz-pc @ may-note else v may-tested end end end
                            elif m if m e i may-arg end
                            v mv-tag MV_LOCAL == how MU_READ > and if v -1 mz-given end
                        end
                    end
                end
            end
        end
        m and-if m.nout@ f.nout@ == end if m.out0@ m.oute@ bor else 0 end let bits in
            f.nout@ for j in
                bits and-if bits j 60 min shr 1 band j m may-text? not and end if MB_MAYBE j may-result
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

# A local's address is stored: what is in the local is not known from here on.
[* | v:int] -> [*]
word may-kept let x in x mv-tag MV_LOCAL == if x -1 mz-given end end end

[* | op:LogOp] -> [*]
word may-word
    let o:LogOp in
        mz-ents @ mz-pc @ 8 * + @ let e in
            e not and-if o mz-frame-op? end if ret end
            # (code called: its address is used)
            o op-known "call" s= if 0 mz-top may-deref end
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
                    e and-if e Entry.flags@ 0x1000000000000 band end if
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

[*, op:LogOp | pc:int] -> [*]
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

# mz-op, for this walk.
[* | pc:int] -> [*]
word may-op
    let pc in
        pc mz-pc! 1 mz-alive!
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
                [17] =>
                    mz-pop
                    err-exits o.a@ ErrorExit.[] let x:ErrorExit in x.drop@ for mz-pop drop end x.zeros@ for 0 mv-num mz-push end end
                    mz-push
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
    end
end

[*] -> [*]
word may-begin
    may-on @ 0 == if ret end
    may-tab @ if may-tab @ hfree end
    nwords @ 8 * halloc dup nwords @ 8 * 0 fill-bytes may-tab!
    may-hot @ if may-hot @ hfree end
    nwords @ 8 + halloc dup nwords @ 8 + 0 fill-bytes may-hot!
    may-seen @ 0 == if MZ_SITES halloc may-seen! end
end

# The `as` of the definition's text.
[*] -> [*]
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

# A result of the word may be none.
[* | entry:Entry] -> [* | bool]
word may-none?
    let e in
        may-hot @ e entry-no + dup u8@ dup if nip 2 == ret end drop
        e may-none-of dup if 2 else 1 end rot swap u8!
    end
end

[* | entry:Entry] -> [* | bool]
word may-none-of
    let e in
        e lw-rec Def.effect@ let w:Effect in
            # (`|` with something right after it: else it is only between the inputs and the outputs)
            w and-if w.text@ w.text_len@ may-other? end not if 0 ret end
        end
        e may-fact let f:MaybeFact in f.out0@ f.oute@ bor 0 != end
    end
end

[*, text:ptr | n:int] -> [* | bool]
word may-other?
    let a n in
        n 1 - 0 max for i in a i + u8@ '|' == and-if a i + 1 + u8@ ' ' > end if 1 ret end end
        0
    end
end

# The definition calls a word whose result may be none.
[*] -> [* | bool]
word may-any?
    mz-n @ for i in
        mz-ents @ i 8 * + @ dup if may-none? if 1 ret end else drop end
    end
    0
end

# (for counting: how many such results the word has, followed or not)
[*, n:int, what:ptr | what-n:int] -> [*]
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

# A definition the stack check could not follow (mz-not-walked has set what it is).
[*] -> [*]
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

# The definition kd-walk was given, after mz-walk.
[* | nin:int] -> [*]
word may-walk
    kw-e @ if else drop ret end
    kw-e @ mz-fact let nin f:MemFact in
        f 0 == if ret end
        kw-e @ mz-e! kw-ops @ mz-ops! kw-n @ mz-n! kw-seen @ mz-seen! kw-tgt @ mz-tgt! kw-sdep @ mz-sdep! kw-end @ mz-end!
        nin f.nin@ max mz-nin!
        mz-n @ 0 == mz-nin @ 60 > or mz-n @ MZ_OPS > or if ret end
        mz-looked @ not if kw-ents @ mz-known! mz-look end
        0 mz-looked!
        # (nothing is told of a library's word, nor of one that calls none with such a result)
        may-on @ 6 band 0 == and-if mz-e @ mz-own? not or-if may-any? not end end if ret end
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
                            mz-inst @ pc 8 * + @ mz-load
                            begin
                                pc may-op
                                1 steps+!
                                steps mz-n @ 60 * > if MZ_ROUNDS mz-fail end
                                mz-alive @ mz-bad @ not and not if break end
                                1 pc+!
                                mz-low @ pc == and-if pc mz-straight? end not if pc may-go break end
                                pc 1 + mz-low!
                            again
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
                mz-n @ for start in
                    mz-inst @ start 8 * + @ mz-bad @ not and if
                        mz-inst @ start 8 * + @ mz-load
                        start let pc in
                            begin
                                pc may-op
                                mz-alive @ mz-bad @ not and not if break end
                                1 pc+!
                                pc mz-straight? not if pc may-go break end
                            again
                        end
                    end
                end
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
