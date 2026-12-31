# What definitions leave, by the kinds the checker finds, and values shown by
# their types (typetable.sl's form: Point(x: 1, y: 2)): the REPL's stack, and
# --emit-model's "leaves".
#
# While ko-tab is there the definitions followed are gone through for their
# kinds (fv-follow's way), and at each return the kinds of the cells left are
# kept (ko-note).

import lang/short_circuit.sl
global ko-tab           # a cell for each definition: its KoLeft (0: not known)
global ko-tabn         # how many (the code that ran may have made more definitions)
global ko-one           # the one asked for (0: all of the program's own)
global ko-kinds         # the REPL's: the kinds of the stack's cells from the bottom (a
global ko-n             # cell each, as kw-st has them), and how many
global ko-cap

# What a definition leaves on the stack.
struct KoLeft
    field from int      # the depth of the first cell (0: the depth it starts at; -1: the
                        # cell on top then)
    field count int
    field kinds ptr     # the kinds, a cell each (0: not known)
end

[* | entry:Entry] -> [* | at:ptr]
word ko-at entry-no 8 * ko-tab @ + end

# Its kinds are wanted.
[* | entry:Entry] -> [* | bool]
word ko-asked?
    let e in
        ko-tab @ 0 == if 0 ret end
        e ko-one @ == if 1 ret end
        # (the REPL's own text too)
        ko-one @ if e lw-rec Def.file@ let f:File in f if f.path@ else 0 end dup if u8@ '<' == end end ret end
        e pm-place drop dup if own-file? 0 != end
    end
end

# A call of a word whose comment gives no kinds: those found of what it leaves.
[*, entry:Entry, d:int | nd:int] -> [*]
word ko-called
    ko-tab @ 0 == if 2drop drop ret end
    let e d nd in
        e ko-at @ as KoLeft let r:KoLeft in
            r and-if d r.from@ + r.count@ + nd == end if
                r.count@ for i in
                    r.kinds@ i 8 * + @ let k in k if d r.from@ + i + k kw! end end
                end
            end
        end
    end
end

# A definition's kinds are gone through (kw-ops-round): what was kept of the
# round before is forgotten; one of the REPL's finds the session's stack.
[*] -> [*]
word ko-start
    ko-tab @ 0 == if ret end
    kw-e @ ko-at let at in at @ if at @ KoLeft.kinds@ hfree at @ hfree at 0 ! end end
    kw-e @ ko-one @ != if ret end
    kw-nin @ ko-n @ min for i in -1 i - ko-kinds @ ko-n @ 1 - i - 8 * + @ kw! end
end

# The kind of the cell i of the count left: the one found, else its comment's.
[*, i:int | count:int] -> [* | c:int]
word ko-left
    let i count in
        i kw-nin @ - kw@ dup -1 == if drop 0 end 0xffffff band
        dup if ret end
        kw-e @ kf-of let s:Sig in
            s 100 < if ret end
            s.ins@ kw-nin @ == s.outs@ count == and if drop s s.ins@ i + kf-cell SigCell.kind@ 0xffffff band end
        end
    end
end

# A return at that depth: the kinds of the cells left (those the returns
# before did not have there: not known).
[* | d:int] -> [*]
word ko-note
    ko-tab @ 0 == if drop ret end
    kw-nin @ + 0 max kw-e @ ko-at
    let n at in
        at @ 0 == if
            KoLeft.size halloc as KoLeft dup at swap !
            let r:KoLeft in
                0 kw-nin @ - r.from! n r.count! n 1 + 8 * halloc r.kinds!
                n for i in r.kinds@ i 8 * + i n ko-left ! end
            end
            ret
        end
        at @ as KoLeft
        let r:KoLeft in
            r.count@ n != if 0 r.count! ret end
            n for i in r.kinds@ i 8 * + let k in k @ i n ko-left != if k 0 ! end end end
        end
    end
end

global ko-seen          # a byte for each definition: ko-fields went through it
global ko-seenc

# The words of structs' fields that the definition, or one it calls, names and
# that are not defined (compile-time code runs them without: sw-late) made,
# for their effects.
[* | entry:Entry] -> [*]
word ko-fields
    let e in
        e entry-no ko-seenc @ >= if
            nwords @ 1024 + let c in
                ko-seen @ if ko-seen @ c hrealloc else c halloc end dup ko-seen!
                ko-seenc @ + c ko-seenc @ - 0 fill-bytes c ko-seenc!
            end
        end
        ko-seen @ e entry-no + dup u8@ if drop ret end 1 u8!
        e lw-rec dup Def.logged@ if dup Def.ops@ swap Def.ops_end@ else drop 0 0 end
        let o:LogOp end_ in
            while o end_ < do
                o.kind@ 3 == o.n@ 0 > and if
                    o.a@ o.n@ find-name let was in
                        was if was ko-fields
                        elif o.a@ o.n@ sw-read if o.a@ o.n@ sw-compile end
                    end
                end
                LogOp.size o+!
            end
        end
    end
end

[* | entry:Entry] -> [*]
word ko-effect dup Entry.name@ swap Entry.name_len@ fx-effect-of 2drop 2drop end

# The definition followed (0: all of the program's own): ko-tab has what they
# leave, until ko-done.
[* | entry:Entry] -> [*]
word ko-follow
    ko-one!
    nwords @ dup ko-tabn!
    1023 + -1024 band 8 * halloc dup nwords @ 8 * 0 fill-bytes ko-tab!    # (room as kf-tab's)
    fv-seeing 1 !
    kw-begin
    fx-sp fx-scr ! fx-td 0 !
    fx-tab nwords @ FxRec.size * 0 fill-bytes
    ko-one @ if ko-one @ ko-effect else
        nwords @ for i in
            dict i Entry.[] let e in
                e fv-dead? not and-if e ko-asked? end if e ko-effect end
            end
        end
    end
    kw-wn 0 ! fv-seeing 0 !
end

[*] -> [*]
word ko-done
    ko-tabn @ for i in ko-tab @ i 8 * + @ dup if dup KoLeft.kinds@ hfree hfree else drop end end
    ko-tab @ hfree 0 ko-tab! 0 ko-one!
end

# --emit-model's "leaves" of the program's own definitions, in their maps: a
# kind's name for each cell they leave ("": not known, and a tuple's cells
# after its first).
[*, defs:CtList | maps:CtList] -> [*]
word ko-leaves
    # (what the checks found of the definitions, put back after)
    nwords @ FxRec.size * halloc
    let ds:CtList ms:CtList was in
        was fx-tab nwords @ FxRec.size * copy-back
        0 ko-follow
        ds.count@ for i in
            ds i list-at Value.payload@ as Entry ko-at @ as KoLeft let r:KoLeft in
                r if
                    list-make let l in
                        r.count@ for k in
                            r.kinds@ k 8 * + @
                            let c in
                                l 1 c kc-id 0 > c 16 shr 255 band 0 == c kc-id kd-form 6 != or and if c kc-id kd-name else "" end ct-str list-push
                            end
                        end
                        ms i list-at Value.payload@ "leaves" 2 l map-sput
                    end
                end
            end
        end
        ko-done
        fx-tab was nwords @ FxRec.size * copy-back
        was hfree
    end
end

[*, to:ptr, from:ptr | n:int] -> [*]
word copy-back let to_ from n in from to_ n copy-bytes end end

# ---- The types as a table ----------------------------------------------------

global ko-added         # what the table has: a pair of cells a type, a kind's id or
                        # -1 - a struct's number, and where it is (a dyn_arr)

# An enum's or a bits type's names.
[*, b:ptr, t:int | members:CtList] -> [*]
word ko-members
    let b t ms:CtList in
        ms.count@ for i in
            ms i list-at Value.payload@ let m in
                b t i m "name" pm-get str-text "" TM_NONE 0 -1 0 m "value" pm-get tt_member!
            end
        end
    end
end

# Where the type is in the table (0: it is not).
[* | key:int] -> [* | t:int]
word ko-known
    let k in
        ko-added @ da_len 2 / for i in ko-added @ i 2 * da_get k == if ko-added @ i 2 * 1 + da_get ret end end
        0
    end
end

[*, key:int | t:int] -> [* | t:int]
word ko-add let k t in ko-added @ k da_push t da_push ko-added! t end end

# An enum's or a bits type's names in the table; 0 when they are not known.
[*, b:ptr | kind:int] -> [* | t:int]
word ko-add-kind
    dup ko-known let b k was in
        was if was ret end
        k dw-named-members let ms:CtList in
            ms 0 == if 0 ret end
            k b k kd-name k kd-form 8 == if TF_BITS else TF_ENUM end 8 8 ms.count@ tt_add ko-add
            dup b swap ms ko-members
        end
    end
end

# A struct or a variant in the table, with the types its fields hold.
[*, b:ptr | struct:int] -> [* | t:int]
word ko-add-struct
    let b i in
        -1 i - ko-known dup if ret end drop
        i sr-ent let r:StructRec in
            i pm-variant? if
                r.name@ r.name_len@ dw-members let cs:CtList in
                    -1 i - b r.name@ r.name_len@ TF_VARIANT r.bytes@ 8 cs.count@ tt_add ko-add
                    let t in cs.count@ for c in b t c cs c list-at Value.payload@ ko-case end t end
                end
                ret
            end
            -1 i - b r.name@ r.name_len@ r.form@ ko-struct-form r.bytes@ 8 r.count@ tt_add ko-add
            let t in r.count@ for k in b t k r.first@ k + sf-ent ko-field end t end
        end
    end
end

[* | form:int] -> [* | form:int]
word ko-struct-form match [0] => TF_STRUCT [2] => TF_CUNION [_] => TF_CSTRUCT end end

# A variant's case, a type of its own when it has fields.
[*, b:ptr, t:int, i:int | case:CtMap] -> [*]
word ko-case
    let b t i m in
        m "name" pm-get str-text m "fields" pm-get
        let na nn fs:CtList in
            fs if fs.count@ else 0 end 0
            let n c in
                n if
                    b na nn TF_CASE n 1 + 8 * 8 n tt_add c!
                    n for k in
                        fs k list-at Value.payload@ let f in
                            f "kind" pm-get dup if str-text dup if kd-find-last-exact else 2drop -1 end else drop -1 end
                            b swap 1 ko-value
                            let ka kn what type in
                                b c k f "name" pm-get str-text ka kn what type -1 8 k 1 + 8 * tt_member!
                            end
                        end
                    end
                end
                b t i na nn "" TM_NONE c -1 0 m "value" pm-get tt_member!
            end
        end
    end
end

# What a cell of the kind (-1: none) holds, as a member of the table (case:
# in a variant's case, which has a struct by its address).
[*, b:ptr, kind:int | case:bool] -> [*, name:ptr, len:int, what:int | type:int]
word ko-value
    let b k case in
        k 0 < if "int" TM_INT 0 ret end
        k kd-name
        let na nn in
            while k kd-form dup 4 == swap 9 == or and-if k kd-base k != end do k kd-base k! end
            k kd-form match
                [3] => na nn TM_FLOAT 0
                [7] => b k ko-add-kind let t in na nn t if TM_TYPE else TM_INT end t end
                [8] => b k ko-add-kind let t in na nn t if TM_TYPE else TM_INT end t end
                [5] =>
                    k kd-ent Kind.struct@ let s in
                        s and-if case or-if s 1 - pm-variant? end end if na nn TM_TYPE b s 1 - ko-add-struct
                        else na nn TM_PTR 0 end
                    end
                [2] => na nn TM_PTR 0
                [_] => na nn TM_INT 0
            end
        end
    end
end

# A struct's field.
[*, b:ptr, t:int, i:int | field:FieldRec] -> [*]
word ko-field
    let b t i f:FieldRec in
        f.access@ dup 9 == if drop 0 end
        let ac in
            f.struct@ if
                b t i f.name@ f.name_len@ f.type@ f.type_len@ TM_STRUCT b f.struct@ 1 - ko-add-struct
                f.count@ f.bytes@ f.off@ tt_member! ret
            end
            ac 0 == if
                b t i f.name@ f.name_len@ "" TM_BYTES 0 f.open@ 1 - f.bytes@ f.count@ 1 max * f.off@ tt_member! ret
            end
            b f sf-kind 0 ko-value
            let ka kn what type in
                f.type@ f.type_len@ "f64" s= ac 8 == or if TM_FLOAT what!
                elif ac 2 == ac 4 == or ac 6 == or if TM_UINT what!
                elif what TM_INT == if f.type@ f.type_len@ "u64" s= f.type@ f.type_len@ "size_t" s= or if TM_UINT what! end end
                b t i f.name@ f.name_len@ f.type@ f.type_len@ what type f.count@ dup 0 < if drop -1 end f.bytes@ f.off@ tt_member!
            end
        end
    end
end

# ---- A value shown -----------------------------------------------------------

# The number in the 1 to 8 bytes there, which may be no memory at all.
[*, addr:ptr | len:int] -> [*, any | ok:bool]
word ko-read
    let a n in
        # (an iovec of here and one of there, then the cell read into)
        40 alloc
        let io in
            io io 32 + ! io 8 + n ! io 16 + a ! io 24 + n ! io 32 + 0 !
            syscall.getpid io 1 io 16 + 1 0 syscall.process_vm_readv n ==
            io 32 + @ swap
            io 40 free
        end
    end
end

[*] -> [* | how:TypeShow]
word ko-how
    TypeShow.size halloc as TypeShow
    let h:TypeShow in &ko-read h.read! 3 h.depth! 10 h.items! 400 h.width! 1 h.text! h end
end

# The value of an enum or bits type (its kind) or the struct at v (-1 - its
# number).
[*, sb:ptr, v:any, key:int | how:TypeShow] -> [* | sb:ptr]
word ko-type-text
    let sb v key how in
        16 da_new ko-added!
        tt_new let b in
            b key 0 < if -1 key - ko-add-struct else key ko-add-kind end
            let t in
                b tt_done let table in
                    t if sb v table 0 tt_at how type_show else sb v strbuf_append_int end sb!
                    table hfree
                end
            end
        end
        ko-added @ da_free
        sb
    end
end

# A cell of the kind, when its kind says more than its number does.
[*, sb:ptr, v:float | kind:int] -> [*, sb:ptr | shown:bool]
word ko-text
    let sb v k in
        k 0 <= if sb 0 ret end
        while k kd-form dup 4 == swap 9 == or and-if k kd-base k != end do k kd-base k! end
        k kd-form match
            [3] => sb v f>str_short strbuf_append 1 ret
            [7] => k
            [8] => k
            [5] => k kd-ent Kind.struct@ dup if 0 swap - else drop 0 end
            [_] => 0
        end
        let key in
            key 0 == if sb 0 ret end
            key 0 > if key dw-named-members 0 == if sb 0 ret end end
            ko-how let how in sb v key how ko-type-text how hfree end
            1
        end
    end
end

# ---- The REPL's stack --------------------------------------------------------

# How many cells the session's stack has.
[*] -> [* | n:int]
word ko-depth ct-sp @ ct-stack - Value.size / end

# Room for the kinds of n cells; the cells that are new are of none.
[* | n:int] -> [*]
word ko-keep
    let n in
        n ko-cap @ > if
            n 64 + let c in
                ko-kinds @ if ko-kinds @ c 8 * hrealloc else c 8 * halloc end ko-kinds!
                c ko-cap!
            end
        end
        n ko-n @ - dup 0 > if for i in ko-kinds @ ko-n @ i + 8 * + 0 ! end else drop end
        n ko-n!
    end
end

# A run word of an input is about to run: what it leaves, by its code.
[* | entry:Entry] -> [*]
word ko-before
    # (cells an immediate word put there or took have no kind that is known)
    ko-depth dup ko-n @ != if 0 ko-n! end ko-keep
    dup ko-fields ko-follow
end

# It ran: the kinds of what is on the stack now, none known when it is not
# as deep as its code says.
[* | entry:Entry] -> [*]
word ko-after
    ko-at @ as KoLeft
    let r:KoLeft in
        r if ko-n @ r.from@ + dup r.count@ + ko-depth == over 0 >= and else 0 0 end
        let at ok in
            ok if
                ko-depth ko-keep
                r.count@ for i in ko-kinds @ at i + 8 * + r.kinds@ i 8 * + @ ! end
            else 0 ko-n! ko-depth ko-keep end
        end
    end
    ko-done
end

# The stack's cell i (from the bottom) said for :stack by its kind, a space
# before it: a struct, an enum's name, a float, a text for its two cells.
[* | i:int] -> [* | shown:bool]
word ko-show
    let i in
        ko-depth ko-n @ != if 0 ret end
        ct-stack i Value.[] let v:Value in
            v.kind@ if 0 ret end
            ko-kinds @ i 8 * + @ let c in
                c kc-id K-STR == if i c 16 shr 255 band ko-show-str ret end
                128 strbuf_new " " strbuf_append v.payload@ c c kc-id kd-form 6 == if drop -1 else kc-id end ko-text
                let sb ok in
                    ok if sb strbuf_str tb-append end
                    sb strbuf_free ok
                end
            end
        end
    end
end

# `:TYPE` said for the stack's cell i (from the bottom): not for one that is not
# known, a str's second cell, nor one whose text (in ct-tb, from there on) begins
# with the type's name, as a struct's and an enum's.
[*, i:int | from:int] -> [*]
word ko-show-type
    let i from in
        ko-depth ko-n @ != if ret end
        ct-stack i Value.[] Value.kind@ if ret end
        ko-kinds @ i 8 * + @ let c in
            c kc-id let id in
                id 0 == c 16 shr 255 band 0 != or if ret end
                id kd-shown let a n in
                    ct-tb from + 1 + ct-tb-n @ from - 1 - a n starts_with? if ret end
                    "\e[2m" tb-rp-c ':' tb-byte a n tb-append "\e[0m" tb-rp-c
                end
            end
        end
    end
end

# A str's cell: its text for the first, nothing more for the second; as
# numbers when there is no such text.
[*, i:int | part:int] -> [* | shown:bool]
word ko-show-str
    let i part in
        i part - 0 max let at in
            at 1 + ko-n @ >= if 0 ret end
            ko-kinds @ at 8 * + @ kc-id K-STR == ko-kinds @ at 1 + 8 * + @ 0xffffff band K-STR 0x10000 bor == and not if 0 ret end
            ct-stack at Value.[] Value.payload@ ct-stack at 1 + Value.[] Value.payload@
            let a n in
                n 0 < if 0 ret end
                128 strbuf_new " " strbuf_append a n ko-how let sb a2 n2 how in
                    sb a2 n2 how type_show_text how hfree
                    let s ok in
                        ok part 0 == and if s strbuf_str tb-append end
                        s strbuf_free ok
                    end
                end
            end
        end
    end
end
