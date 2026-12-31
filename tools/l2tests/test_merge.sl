# `l2 merge` (tools/l2merge.sl, built by selfhost/l2s): two changed copies
# of a file merged by its definitions.  Fixtures: what both sides add at one
# place, the same word changed, moved, renamed, removed; names defined twice;
# tables; files it leaves to git.  The driver, installed in a repository of
# the test's, in a real `git merge`.  And random edits of a program's words
# by two sides: the merge has each side's edits, once, and compiles.
#
#   MERGE_SEED=1 MERGE_CASES=400   the random part's options

import ./tools_support.sl
import ./fuzz_support.sl
import rand.sl
import dyn_arr.sl
import lang/short_circuit.sl

global g_tool       # the tool (a path), built by before-all
global g_tool_n

[*] -> [*, ptr | int]
word tool-path "l2merge" scratch-path end

before-all
    "selfhost/l2s" root-path exists? not if ret end
    tool-path str_copy g_tool_n! g_tool!
    root "selfhost/l2s" root-path _sup_command "tools/l2merge.sl" root-path cmd_arg "--no-cache" cmd_arg
    "-o" cmd_arg g_tool @ g_tool_n @ cmd_arg 300000 cmd_timeout run
    code if "building tools/l2merge.sl failed:\n" err str_cat eputs end
end

# What the tool makes of them; code is its status.
[*, base:ptr, base_len:int, ours:ptr, ours_len:int, theirs:ptr | theirs_len:int] -> [*, text:ptr | len:int]
word merged
    let b bn o on t tn in
        "selfhost/l2s" root-path "the compiler the tool is built by" require
        "base.sl" b bn write-scratch 2drop "ours.sl" o on write-scratch 2drop "theirs.sl" t tn write-scratch 2drop
        scratch g_tool @ g_tool_n @ _sup_command "base.sl ours.sl theirs.sl" args run
        code 1 > code 0 < or if "the merge failed:\n" report str_cat fail-test end
        "ours.sl" read-scratch
    end
end

# The merge has no conflict and is the text.
[*, text:ptr, len:int, expected:ptr | expected_len:int] -> [*]
word clean= assert-str= code 0 assert= end

[*, text:ptr, len:int, expected:ptr | expected_len:int] -> [*]
word conflict= assert-str= code 1 assert= end

# ---------------------------------------------------------------------------
#  Definitions
# ---------------------------------------------------------------------------

test "both add words at one place"
    "word a\n    1\nend\n\nword z 0 end\n"
    "word a\n    1\nend\n\n# (new)\nword b\n    2\nend\n\nword z 0 end\n"
    "word a\n    1\nend\n\nword c\n    3\nend\n\nword z 0 end\n"
    merged
    "word a\n    1\nend\n\n# (new)\nword b\n    2\nend\n\nword c\n    3\nend\n\nword z 0 end\n" clean=
end

test "both add words at the end, and one of them has no newline"
    "word a 1 end\n" "word a 1 end\nword b 2 end" "word a 1 end\nword c 3 end\n" merged
    "word a 1 end\nword b 2 end\nword c 3 end\n" clean=
end

test "both add a section's comment and words"
    "word a 1 end\n"
    "word a 1 end\n\n# more\n\nword b\n    2\nend\n"
    "word a 1 end\n\n# more\n\nword c\n    3\nend\n" merged
    "word a 1 end\n\n# more\n\nword b\n    2\nend\n\nword c\n    3\nend\n" clean=
end

test "words beside each other changed"
    "word a 1 end\nword b 2 end\nword c 3 end\n"
    "word a 10 end\nword b 2 end\nword c 3 end\n"
    "word a 1 end\nword b 20 end\nword c 3 end\n" merged
    "word a 10 end\nword b 20 end\nword c 3 end\n" clean=
end

test "a word's comment and its first line"
    "[*] -> [* | n:int]\nword a\n    1\nend\n"
    "[*] -> [* | n:int]\nword a\n    1\nend\n"
    "[*] -> [* | n:int]\ninline word a\n    1\nend\n" merged
    "[*] -> [* | n:int]\ninline word a\n    1\nend\n" clean=
end

test "one word changed on both sides: a conflict in it only"
    "word a\n    1\n    dup\n    drop\nend\n\nword z 0 end\n"
    "word a\n    2\n    dup\n    drop\nend\n\nword b 5 end\n\nword z 0 end\n"
    "word a\n    3\n    dup\n    drop\nend\n\nword c 6 end\n\nword z 0 end\n" merged
    "word a\n<<<<<<< ours\n    2\n=======\n    3\n>>>>>>> theirs\n    dup\n    drop\nend\n\nword b 5 end\n\nword c 6 end\n\nword z 0 end\n" conflict=
end

test "one word's lines apart merge as git's"
    "word a\n    1\n    dup\n    nip\n    drop\nend\nword b 1 end\n"
    "word a\n    2\n    dup\n    nip\n    drop\nend\nword b 2 end\n"
    "word a\n    1\n    dup\n    nip\n    ignore\nend\nword c 3 end\nword b 1 end\n" merged
    "word a\n    2\n    dup\n    nip\n    ignore\nend\nword c 3 end\nword b 2 end\n" clean=
end

test "moved by one, changed by the other"
    "word a\n    1\nend\n\nword b\n    2\nend\n\nword c\n    3\nend\n"
    "word b\n    2\nend\n\nword c\n    3\nend\n\nword a\n    1\nend\n"
    "word a\n    10\nend\n\nword b\n    2\nend\n\nword c\n    3\nend\n" merged
    "word b\n    2\nend\n\nword c\n    3\nend\n\nword a\n    10\nend\n" clean=
end

test "removed by one, changed by the other: a conflict"
    "word a\n    1\nend\n\nword b\n    2\nend\n" "word b\n    2\nend\n" "word a\n    3\nend\n\nword b\n    2\nend\n" merged
    2dup "<<<<<<< ours\n=======\nword a\n    3\nend\n" assert-contains
    code 1 assert= 2drop
end

test "both add one word, not the same: a conflict; the same: one"
    "word z 0 end\n" "word a 1 end\nword z 0 end\n" "word z 0 end\nword a 2 end\n" merged
    "<<<<<<< ours\nword a 1 end\n=======\nword a 2 end\n>>>>>>> theirs\nword z 0 end\n" conflict=
    "word z 0 end\nword y 0 end\n" "word a 1 end\nword z 0 end\nword y 0 end\n" "word z 0 end\nword y 0 end\nword a 1 end\n" merged
    "word a 1 end\nword z 0 end\nword y 0 end\n" clean=
end

test "imports and constants both add"
    "import a.sl\n\nconst A 1\n" "import a.sl\nimport b.sl\n\nconst A 1\nconst B 2\n" "import a.sl\nimport c.sl\n\nconst A 1\nconst C 3\n" merged
    "import a.sl\nimport b.sl\nimport c.sl\n\nconst A 1\nconst B 2\nconst C 3\n" clean=
    # (the next free number, taken by both)
    "const A 7\n" "const A 7\nconst B 8\n" "const A 7\nconst C 8\n" merged
    "const A 7\n<<<<<<< ours\nconst B 8\n=======\nconst C 8\n>>>>>>> theirs\n" conflict=
end

test "text outside definitions: git's conflict"
    "# one\n\nword a 1 end\n" "# two\n\nword a 1 end\n\nword b 2 end\n" "# three\n\nword a 1 end\n\nword c 3 end\n" merged
    "<<<<<<< ours\n# two\n=======\n# three\n>>>>>>> theirs\n\nword a 1 end\n\nword b 2 end\n\nword c 3 end\n" conflict=
end

test "strings, quotations and assembly are not read for definitions"
    "word a\n    \"\nword b 1 end\n\" puts\nend\n:asm c {\nword:\n    ret\n}\nmacro m ` word d\nend `  ;\n"
    let b bn in
        b bn b bn "word x 1 end\n" str_cat b bn "word y 1 end\n" str_cat merged
        b bn "word x 1 end\nword y 1 end\n" str_cat clean=
    end
end

test "names defined twice in a file (ifdef)"
    "ifdef X\nword a 1 end\nelsedef\nword a 2 end\nendif\n"
    let b bn in
        b bn b bn "word x 1 end\n" str_cat "ifdef X\nword a 1 end\nelsedef\nword a 3 end\nendif\nword y 1 end\n" merged
        "ifdef X\nword a 1 end\nelsedef\nword a 3 end\nendif\nword x 1 end\nword y 1 end\n" clean=
    end
end

test "an ifdef and a word at one place: a conflict"
    "word a 1 end\n" "word a 1 end\nifdef X\nword b 2 end\nendif\n" "word a 1 end\nifdef Y\nword c 3 end\nendif\n" merged
    "word a 1 end\n<<<<<<< ours\nifdef X\nword b 2 end\n=======\nifdef Y\nword c 3 end\n>>>>>>> theirs\nendif\n" conflict=
    "word a 1 end\n" "word a 1 end\nifdef X\nword b 2 end\nendif\n" "word a 1 end\nword c 3 end\n" merged
    "word a 1 end\n<<<<<<< ours\nifdef X\nword b 2 end\nendif\n=======\nword c 3 end\n>>>>>>> theirs\n" conflict=
end

test "a word goes before the other side's new section"
    "word a 1 end\n" "word a 1 end\n\n# more\n\nword b 2 end\n" "word a 1 end\nword c 3 end\n" merged
    "word a 1 end\nword c 3 end\n\n# more\n\nword b 2 end\n" clean=
end

test "a word that does not end: git's merge"
    "word a\n    1\nword b 2 end\n" "word a\n    1\nword b 2 end\nword c 3 end\n" "word a\n    1\nword b 2 end\nword d 3 end\n" merged
    "word a\n    1\nword b 2 end\n<<<<<<< ours\nword c 3 end\n=======\nword d 3 end\n>>>>>>> theirs\n" conflict=
end

# ---------------------------------------------------------------------------
#  Tables
# ---------------------------------------------------------------------------

# A word with the entries (one letter each) in a string.
[*, rows:ptr | rows_len:int] -> [*, text:ptr | len:int]
word table
    let r n in
        64 strbuf_new "word t\n    \"" strbuf_append
        n for i in "~~~ " strbuf_append r i + u8@ strbuf_append_char "\\ntext of " strbuf_append r i + u8@ strbuf_append_char "\\n\\n" strbuf_append end
        "\"\nend\n" strbuf_append strbuf_str
    end
end

test "entries of a long string"
    "abcdef" table "axbcdef" table "abcdyef" table merged "axbcdyef" table clean=
    # (at one place)
    "abcdef" table "abxcdef" table "abyzcdef" table merged "abxyzcdef" table clean=
    # (one of them twice)
    "abcdef" table "abxcdef" table "abxycdef" table merged 2drop code 1 assert=
end

# ---------------------------------------------------------------------------
#  git
# ---------------------------------------------------------------------------

[*, script:ptr | script_len:int] -> [*]
word git-ok
    "export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_AUTHOR_NAME=a GIT_AUTHOR_EMAIL=a@a GIT_COMMITTER_NAME=a GIT_COMMITTER_EMAIL=a@a; set -e; cd repo; "
    2swap str_cat sh-ok
end

test "installed in a repository, and in a merge"
    "selfhost/l2s" root-path "the compiler the tool is built by" require
    "cp " g_tool @ g_tool_n @ str_cat " l2merge; mkdir repo; git init -q -b main repo" str_cat sh-ok
    "repo/a.sl" "word a 1 end\n" write-scratch 2drop
    "../l2merge --install; git add a.sl .gitattributes; git commit -qm base; git checkout -qb other" git-ok
    out "merge.l2.driver = " assert-contains out "*.sl merge=l2" assert-contains
    "repo/a.sl" "word a 1 end\nword b 2 end\n" write-scratch 2drop
    "git commit -qam b; git checkout -q main" git-ok
    "repo/a.sl" "word a 1 end\nword c 3 end\n" write-scratch 2drop
    "git commit -qam c; git merge -q other -m m" git-ok
    "repo/a.sl" read-scratch "word a 1 end\nword c 3 end\nword b 2 end\n" assert-str=
    # (again: nothing is there twice; the program gone: git's merge)
    "../l2merge --install" git-ok out "is there" assert-contains
    "repo/.gitattributes" read-scratch "*.sl merge=l2\n" assert-str=
    "git checkout -q other" git-ok
    "repo/a.sl" "word a 1 end\nword b 4 end\n" write-scratch 2drop
    "git commit -qam b4; git checkout -q main" git-ok
    "repo/a.sl" "word a 1 end\nword c 3 end\nword b 5 end\n" write-scratch 2drop
    "git commit -qam b5; ! git merge -q other" git-ok
    "repo/a.sl" read-scratch "word a 1 end\nword c 3 end\n<<<<<<< HEAD\nword b 5 end\n=======\nword b 4 end\n>>>>>>> other\n" assert-str=
    "git merge --abort; mv ../l2merge ../l2merge.away; ! git merge -q other; mv ../l2merge.away ../l2merge" git-ok
    "repo/a.sl" read-scratch "word b 5 end\n=======\nword b 4 end\n" assert-contains
end

test "the command line"
    scratch g_tool @ g_tool_n @ _sup_command "a b" args run code 129 assert=
    scratch g_tool @ g_tool_n @ _sup_command "a b c" args run code 129 assert= err "cannot read a" assert-contains
    scratch g_tool @ g_tool_n @ _sup_command "--help" args run code 0 assert= out "l2 merge" assert-contains
end

# ---------------------------------------------------------------------------
#  Random edits
# ---------------------------------------------------------------------------

# A piece of the program: a word with a comment, a word on one line, a
# constant, or a section's comment.
struct Piece
    field id int
    field kind int      # 0 a word, 1 one on a line, 2 a constant, 3 a comment
    field doc int       # the numbers in its comment and in its lines: each edit's
    field v1 int        # number is there once
    field v2 int
    field v3 int
end

global f_rng
global f_next       # the next number
global f_moved      # the side moved a piece

[* | int] -> [* | int]
word below f_rng @ swap rng_below end

[*] -> [* | any]
word fresh f_next @ dup 1 + f_next! end

[* | kind:int] -> [* | piece:Piece]
word piece-new
    Piece.size alloc let kind p:Piece in
        kind p.kind! fresh p.id! fresh p.doc! fresh p.v1! fresh p.v2! fresh p.v3! p
    end
end

[*, sb:ptr | piece:Piece] -> [* | sb:ptr]
word piece-put
    let sb p:Piece in
        sb
        p.kind@ 0 == if
            "#w" +s p.id@ +n " [*] -> [*]\n# (" +s p.doc@ +n ")\nword w" +s p.id@ +n "\n    " +s p.v1@ +n " drop\n    if-odd\n    " +s
            p.v2@ +n " drop\n    if-odd\n    " +s p.v3@ +n " drop\nend\n\n" +s
        elif p.kind@ 1 == if "word w" +s p.id@ +n " " +s p.v1@ +n " end\n" +s
        elif p.kind@ 2 == if "const C" +s p.id@ +n " " +s p.v1@ +n "\n" +s
        else "# ---- section " +s p.id@ +n "\n\n" +s end
    end
end

[* | pieces:ptr] -> [*, text:ptr | len:int]
word program-text
    let l in
        1024 strbuf_new "import stdlib.sl\n\nword if-odd end\n\n" +s
        l da_len for i in l i da_get piece-put end
        "\nword main 0 end\n" +s strbuf_str
    end
end

# Another list, with one to five edits.
[* | pieces:ptr] -> [* | pieces:ptr]
word edited
    da_clone 0 f_moved!
    let l in
        5 below 1 + for
            l da_len 0 == if l 0 piece-new da_push l! end
            l da_len below 10 below
            let at how in
                l at da_get let p:Piece in
                    how 3 < p.kind@ 3 == or if l at 3 below piece-new da_insert l! continue end
                    how 3 == if l at da_remove drop l! continue end
                    how 4 == if
                        1 f_moved!
                        l at da_remove swap l! let moved in l l da_len below moved da_insert l! end continue
                    end
                    # (changed: a copy)
                    Piece.size alloc let q:Piece in
                        q p Piece.size memcpy 2drop
                        p.kind@ if 0 else 4 below end let which in
                            which 0 == if fresh q.v1!
                            elif which 1 == if fresh q.v2!
                            elif which 2 == if fresh q.v3!
                            else fresh q.doc! end
                        end
                        l at q da_set_at
                    end
                end
            end
        end
        l
    end
end

# 0: none.
[*, pieces:ptr | id:int] -> [* | piece:any]
word with-id
    let l id in
        l da_len for i in l i da_get dup Piece.id@ id == if ret end drop end
        0
    end
end

[*, base:int, ours:int | theirs:int] -> [*, value:int | clash:int]
word field-merge
    let b o t in
        o t == if o 0 ret end
        o b == if t 0 ret end
        t b == if o 0 ret end
        o 1
    end
end

global f_clash      # both sides changed one thing
global f_touched    # both sides changed one piece

# What the merge must have (0: nothing), each 0 where there is none.
[*, base:Piece, ours:Piece | theirs:Piece] -> [* | piece:Piece|0]
word piece-merge
    let b:Piece o:Piece t:Piece in
        b 0 == if o if o else t end ret end
        o 0 == t 0 == and if 0 ret end
        o 0 == if t b same-piece? not if 1 f_clash! end 0 ret end
        t 0 == if o b same-piece? not if 1 f_clash! end 0 ret end
        o b same-piece? not t b same-piece? not and if 1 f_touched! end
        Piece.size alloc let r:Piece in
            r b Piece.size memcpy 2drop
            b.doc@ o.doc@ t.doc@ field-merge if 1 f_clash! end r.doc!
            b.v1@ o.v1@ t.v1@ field-merge if 1 f_clash! end r.v1!
            b.v2@ o.v2@ t.v2@ field-merge if 1 f_clash! end r.v2!
            b.v3@ o.v3@ t.v3@ field-merge if 1 f_clash! end r.v3!
            r
        end
    end
end

[*, ptr | ptr] -> [* | bool]
word same-piece? Piece.size memeq end

# The piece without the blank line after it.
[* | piece:Piece] -> [*, text:ptr | len:int]
word piece-lines
    64 strbuf_new swap piece-put strbuf_str
    2dup "\n\n" ends_with? if 1 - end
end

[*, text:ptr, len:int | piece:Piece] -> [* | n:int]
word times-in
    let a n p in
        p piece-lines let s sn in a n s sn count_of end
    end
end

# A number of a side's piece is in the merge, when the side put it there.
[*, text:ptr, len:int, base:int | side:int] -> [* | bool]
word number-in?
    let a n b v in b v == or-if a n v int>str contains? end end
end

[*, text:ptr, len:int, base:Piece | piece:Piece] -> [* | bool]
word edits-in?
    let a n b:Piece p:Piece in
        a n b if b.v1@ else 0 end p.v1@ number-in?
        p.kind@ if ret end
        a n b if b.v2@ else 0 end p.v2@ number-in? and a n b if b.v3@ else 0 end p.v3@ number-in? and
        a n b if b.doc@ else 0 end p.doc@ number-in? and
    end
end

# The pieces that are in the merge are there in the list's order.
[*, text:ptr, len:int, pieces:ptr | merged:ptr] -> [* | bool]
word in-order?
    let a n l m in
        0 let last in
            l da_len for i in
                m l i da_get Piece.id@ with-id let p in
                    p 0 == if continue end
                    p piece-lines let s sn in
                        a n s sn index_of dup last < if drop 0 ret end last!
                    end
                end
            end
            1
        end
    end
end

# A failure's text with the three files after it.
[*, text:ptr, len:int, base:ptr, ours:ptr | theirs:ptr] -> [*, text:ptr | len:int]
word with-sides
    let b o t in
        "\n--- base\n" str_cat b program-text str_cat "\n--- ours\n" str_cat o program-text str_cat
        "\n--- theirs\n" str_cat t program-text str_cat
    end
end

# How many lines are not blank.
[*, text:ptr | len:int] -> [* | n:int]
word full-lines
    lines let l in 0 l strlist_len for i in l i strlist_get trim nip if 1 + end end end
end

# One side has the piece, and moved some, and the other removed it.
[*, base:any, ours:any, theirs:any, o_moved:any | t_moved:any] -> [*, piece:any | bool]
word moved-away
    let b o t o_moved t_moved in
        o if o else t end o_moved o 0 != and t 0 == and t_moved t 0 != and o 0 == and or
    end
end

[* | seed:int] -> [* | clean:any]
word fuzz-case
    let seed in
        RNG_SIZE alloc seed xs64_init f_rng! 100 f_next!
        24 da_new 6 below 4 + for 10 below let k in k 5 < if 0 elif k 7 < if 1 elif k 9 < if 2 else 3 end end piece-new da_push end
        0 f_clash! 0 f_touched!
        dup edited f_moved @ 2 pick edited f_moved @
        let b o o_moved t t_moved in
            24 da_new
            b da_len for i in
                b i da_get let p in
                    # (a section's comment moves against the words around it:
                    # unclear beside what the other side adds)
                    p Piece.kind@ 3 == o_moved t_moved or and if 1 f_touched! end
                    # (moved by one, removed by the other: unclear)
                    p o p Piece.id@ with-id t p Piece.id@ with-id o_moved t_moved moved-away if drop 1 f_touched! continue end drop
                    p o p Piece.id@ with-id t p Piece.id@ with-id piece-merge dup if da_push else drop end
                end
            end
            o da_len for i in o i da_get let p in b p Piece.id@ with-id 0 == if p da_push end end end
            t da_len for i in t i da_get let p in b p Piece.id@ with-id 0 == if p da_push end end end
            let m in
                b program-text o program-text t program-text merged code
                let a n conflict in
                    "seed " seed int>str str_cat let w wn in
                        conflict if
                            f_clash @ f_touched @ or not if w wn ": a conflict, no piece was changed by both\n" str_cat a n str_cat b o t with-sides fail-test end
                            # (nothing is lost: each number of the sides is there)
                            o t 2 for
                                let l in
                                    l da_len for i in
                                        l i da_get let p:Piece in
                                            b p.id@ with-id let q in
                                                q and-if q p same-piece? end if continue end
                                                a n q p edits-in? not if w wn ": an edit is lost\n" str_cat a n str_cat b o t with-sides fail-test end
                                            end
                                        end
                                    end
                                end
                            end
                            0 ret
                        end
                        f_clash @ if w wn ": both changed one thing, no conflict\n" str_cat a n str_cat b o t with-sides fail-test end
                        # (moved by one, removed by the other: it is there or not)
                        b da_len for i in
                            b i da_get let p in
                                p o p Piece.id@ with-id t p Piece.id@ with-id o_moved t_moved moved-away
                                let q away in away if a n q times-in 1 == if m q da_push m! end end end
                            end
                        end
                        m da_len for i in
                            a n m i da_get times-in 1 != if w wn ": a piece is not there once\n" str_cat a n str_cat b o t with-sides fail-test end
                        end
                        # (something was moved: of the blank lines beside it one more or less)
                        m program-text let c cn in o_moved t_moved or if a n full-lines c cn full-lines != else n cn != end end if w wn ": something more is there\n" str_cat a n str_cat b o t with-sides fail-test end
                        t_moved not if a n o m in-order? not if w wn ": not in our order\n" str_cat a n str_cat b o t with-sides fail-test end end
                        o_moved not if a n t m in-order? not if w wn ": not in their order\n" str_cat a n str_cat b o t with-sides fail-test end end
                        scratch "selfhost/l2s" root-path _sup_command "ours.sl --check" args run
                        code if w wn ": the merge does not compile\n" str_cat report str_cat fail-test end
                        1
                    end
                end
            end
        end
    end
end

@timeout 600000
test "random edits of two sides are all in the merge, once"
    "MERGE_SEED" 1 env-int "MERGE_CASES" 300 env-int 0
    let first cases clean in
        cases for i in first i + fuzz-case clean+! end
        # (most have no conflict)
        clean 2 * cases > assert-true
    end
end
