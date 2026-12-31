# repeated - a lint: code that is there several times and could be a word
#
#   l2s -W repeated app.sl
#
# The same tokens in the bodies of the program's words (ct-def-repeats), where
# they can be cut out: whole nodes side by side, with no way out of them
# (`ret`, a `break` of a loop around them), no macro, nothing of the return
# stack and no local of the word's set.  The locals they read become inputs of
# the new word, beside what they take from the stack.  Each is told once, at
# the first place, the others as `related` places; only where the new word
# saves enough (see saving).  Not part of -W all: some of what is alike is
# better left so.

import ../../core/core.sl
import ../../lang/tree.sl
import ../../lang/short_circuit.sl

# How many tokens there must be, and how many fewer the program must have with
# the word.
[*] -> [* | any]
word least-tokens 12 end
compile-only
[*] -> [* | n:int]
word least-saved 14 end
compile-only

[*, map:any | key:any] -> [* | value:any]
word get map-get drop end
compile-only

# The value added to the key's list.
[*, map:any, key:any | value:any] -> [*]
word listed
    let m k v in
        m k map-get if v list-append drop else drop m k list-new v list-append map-set drop end
    end
end
compile-only

[*, text:any | texts:any] -> [* | bool]
word one-of? " " string-split swap list-contains? end
compile-only

[* | defs:any] -> [*]
word run
    map-new "taken" map-new map-set "trees" map-new map-set
    let defs c in
        defs least-tokens ct-def-repeats most-first let found in
            found list-length for i in found i list-get c repeat end
        end
    end
end
compile-only

# Those that may save enough, the ones that may save most first.
[* | repeats:any] -> [* | list:any]
word most-first
    map-new 0 list-new
    let found by most out in
        found list-length for i in
            found i list-get let r in
                r "places" get dup list-length r "tokens" get rot whole-place nil? if 0 saving else called-saving end
                let n in n most max most! n least-saved >= if by n r listed end end
            end
        end
        most 1 + for i in by most i - map-get if out swap list-extend drop else drop end end
        out
    end
end
compile-only

# The first that is all of a word's body; nil: none is.
[* | places:any] -> [* | place:any]
word whole-place
    let l in
        l list-length for i in l i list-get dup "whole?" get if ret end drop end
        nil
    end
end
compile-only

# How many fewer tokens there are with a word: at each place its name and the
# inputs, and once `word NAME ... end`, with a let of the inputs.
[*, times:any, size:any | inputs:any] -> [* | tokens:any]
word saving
    let times size k in
        times size k 1 + - * size 3 + k if k 3 + else 0 end + -
    end
end
compile-only

# With one that is there already.
[*, times:any | size:any] -> [* | tokens:any]
word called-saving 1 - swap 1 - * end
compile-only

# What of it can be cut out, at its places where nothing else was told yet.
# c: {taken trees}, what was told in each word and the words' trees.
[*, repeat:any | c:any] -> [*]
word repeat
    let r c in
        r "places" get c free-places let places in
            places list-length 2 < if ret end
            c places 0 list-get nodes-at let nodes in
                nodes nil? if ret end
                # (between the nodes that stop it)
                nodes list-length 0 let n from in
                    n 1 + for i in
                        i n == or-if nodes i list-get flaws end if
                            i from - let k in
                                k n == if places whole-place else nil end let whole in
                                    whole nil? not if c places n whole called
                                    elif k if c places nodes from i part end
                                end
                            end
                            i 1 + from!
                        end
                    end
                end
            end
        end
    end
end
compile-only

# ---- Places
#
# A place is {def line column end_line end_column}, from its first character
# to after its last.

# Where it is, as a number that grows with the place in the file.
[* | node:any] -> [* | place:any]
word start-of dup "line" get 20 shl swap "column" get + end
compile-only

[* | place:a] -> [* | place:a]
word stop-of dup "end_line" get 20 shl swap "end_column" get + end
compile-only

# Those with nothing told in them.
[*, places:any | c:any] -> [* | places:any]
word free-places
    "taken" get list-new let places taken out in
        places list-length for i in
            places i list-get let p in
                taken p "def" get ct-def-name map-get if p touched? else drop 0 end
                not if out p list-append drop end
            end
        end
        out
    end
end
compile-only

[*, places:any | place:any] -> [* | bool]
word touched?
    let l p in
        l list-length for i in
            l i list-get let q in p start-of q stop-of < q start-of p stop-of < and if 1 ret end end
        end
        0
    end
end
compile-only

# The nodes there (nil: they are no whole nodes).
[*, c:any | place:any] -> [* | nodes:any]
word nodes-at
    let c p in
        c "trees" get p "def" get ct-def-name map-get not if
            drop p "def" get ct-def-tree dup nil? if ret end
            c "trees" get p "def" get ct-def-name 2 pick map-set drop
        end
        p start-of p stop-of nodes-in
    end
end
compile-only

# The nodes from the place from to before to, side by side in the list or in
# one inside it.
[*, nodes:any, from:any | to:any] -> [* | nodes:any]
word nodes-in
    0 let nodes from to i in
        # (the last that begins at or before it)
        while i 1 + nodes list-length < and-if nodes i 1 + list-get start-of from <= end do 1 i+! end
        i nodes list-length >= if nil ret end
        nodes i list-get let n in
            n start-of from == if
                i let j in
                    while j nodes list-length < and-if nodes j list-get start-of to < end do 1 j+! end
                    nodes i j list-slice ret
                end
            end
            # (in the part of it that begins last)
            n "children" map-get not if drop nil ret end
            n "parts" map-get if
                let inner parts in
                    parts list-length for k in
                        parts k list-get start-of from < if
                            parts k list-get "children" map-get if inner! else drop list-new inner! end
                        end
                    end
                    inner
                end
            else drop end
            from to nodes-in
        end
    end
end
compile-only

# ---- What stops it

# The node cannot be cut out.
[* | node:any] -> [* | bool]
word flaws list-new swap list-new swap flaw-bits 0 != swap list-empty? not or end
compile-only

# 1: what cannot be, 2: a way out of a loop around it, 4: the index of a `for`
# around it.  The locals it sets that are not in bound, the names of the blocks
# inside it, are added to set.
[*, set:a, bound:any | node:any] -> [*, set:a | bits:any]
word flaw-bits
    let set bound n in
        n "op" get let op in
            op "int str char float const" one-of? if set 0 ret end
            op "call" string-equal? if set n "token" get token-lexeme call-flaws ret end
            op "local" string-equal? if
                n "set" map-has? if bound n "name" get list-contains? not if set n "name" get list-append drop end end
                set 0 ret
            end
            op "addr" string-equal? if set n "def" map-has? not ret end
            op "break continue" one-of? if set 2 ret end
            op "if while begin for let match list elif else do clause" one-of? not if set 1 ret end
            bound n names-bound 0 let inner bits in
                "children parts" " " string-split let keys in
                    2 for i in
                        n keys i list-get map-get if
                            let l in l list-length for k in set inner l k list-get flaw-bits bits bor bits! drop end end
                        else drop end
                    end
                end
                op "while begin for" one-of? if bits 5 band bits! end
                op "for" string-equal? if n "names" map-has? not if bits 3 band bits! end end
                set bits
            end
        end
    end
end
compile-only

[* | name:any] -> [* | bits:any]
word call-flaws
    let x in
        x "r@" string-equal? if 4 ret end
        x ">r r> rdrop rswap rpick 2>r 2r> get_addr jmp" one-of?
    end
end
compile-only

# With the names the block gives (without their kinds).
[*, bound:any | node:any] -> [* | bound:any]
word names-bound
    "names" map-get if
        let bound names in
            bound list-clone let out in
                names list-length for i in out names i list-get token-lexeme ":" string-split 0 list-get list-append drop end
                out
            end
        end
    else drop end
end
compile-only

# ---- The word it could be
#
# all: what is cut out at each place, {def nodes}.

# The nodes numbered from from to before to of those at each place (nodes: at
# the first), or the ones among them that make a better word, told if that
# saves enough.
[*, c:any, places:any, nodes:any, from:any | to:any] -> [*]
word part
    let c places nodes from to in
        nodes from to list-slice places 0 list-get "def" get places list-length best-cut let cut in
            cut nil? if ret end
            nodes from to list-slice cut "from" get cut "to" get list-slice data? if ret end
            c places cut "from" get from + cut "to" get from + cut-all let all in
                # (some of the same text may be other words)
                all list-length places list-length != if ret end
                c all all cut word-message 0 tell
            end
        end
    end
end
compile-only

# They call one word at most: a table's rows.
[* | nodes:any] -> [* | bool]
word data?
    tree-nodes nil let nodes x in
        nodes list-length for i in
            nodes i list-get dup "op" get "call" string-equal? if
                "name" get let y in
                    x nil? if y x! elif x y string-equal? not if 0 ret end
                end
            else drop end
        end
        1
    end
end
compile-only

# The n nodes at each place are a word's body, the one at the place whole.
[*, c:any, places:any, n:int | whole:any] -> [*]
word called
    let c places n whole in
        c places 0 n cut-all let all in
            all 0 list-get "nodes" get tokens-in let size in
                all list-length size called-saving let saved in
                    saved least-saved < if ret end
                    c all size whole saved called-message
                    # (told at the first that is not it)
                    all 0 list-get "def" get whole "def" get == tell
                end
            end
        end
    end
end
compile-only

# At the first place and those that call the same words (a private word's name
# is another word in another file).
[*, c:any, places:any, from:any | to:any] -> [* | all:any]
word cut-all
    list-new nil let c places from to all calls in
        places list-length for i in
            places i list-get let p in
                c p nodes-at dup nil? if drop else
                    dup list-length to < if drop else
                        from to list-slice let nodes in
                            nodes calls-of let mine in
                                calls nil? if mine calls! end
                                mine calls string-equal? if
                                    all map-new "def" p "def" get map-set "nodes" nodes map-set list-append drop
                                end
                            end
                        end
                    end
                end
            end
        end
        all
    end
end
compile-only

# The names of the definitions the nodes call.
[* | nodes:any] -> [* | text:any]
word calls-of
    tree-nodes list-new let nodes out in
        nodes list-length for i in
            nodes i list-get "def" map-get if out swap ct-def-name list-append drop else drop end
        end
        out " " string-join
    end
end
compile-only

[* | nodes:any] -> [* | n:int]
word tokens-in
    tree-nodes 0 let nodes n in
        nodes list-length for i in
            nodes i list-get let one in
                one "names" map-get if list-length else drop 0 end one "end" map-has? + 1 + n+!
            end
        end
        n
    end
end
compile-only

# Of the nodes side by side the ones that make the best word, {from to size
# takes leaves inputs saved}: what it saves, less something for each cell it
# takes that is not a local and for each it leaves, more after the first (it is
# cut in the middle of what is done with them).  nil: none is good enough.
[*, nodes:any, h:any | times:any] -> [* | cut:any]
word best-cut
    nil least-saved 1 - 4 pick tokens-in let nodes h times best most left in
        nodes h known-nodes let known in
            known list-length for i in
                # (all that is left would not be better)
                times left 0 saving most <= if break end
                left nodes i i 1 + list-slice tokens-in - left!
                known i times most from-node let cut in
                    cut nil? not if cut "worth" get most! cut "from" i map-set "to" cut "count" get i + map-set best! end
                end
            end
        end
        best
    end
end
compile-only

# The best that begins at the node i and is better than most (nil: none).
[*, known:any, i:int, times:any | most:any] -> [* | cut:any]
word from-node
    list-new 0 0 0 nil let known i times most inputs size depth takes best in
        known list-length i - for k in
            known i k + list-get dup nil? if drop break end
            let e in
                e "takes" get depth - takes max takes!
                depth e "takes" get - e "leaves" get + depth!
                size e "size" get + size!
                e "inputs" get let l in
                    l list-length for j in l j list-get let x in inputs x list-contains? not if inputs x list-append drop end end end
                end
            end
            size least-tokens < takes inputs list-length + 4 > or takes depth + 2 > or if continue end
            times size inputs list-length saving let saved in
                saved takes 5 * - takes depth + 3 * - takes depth + 1 - 0 max 2 * - let worth in
                    worth most > if
                        worth most!
                        map-new "count" k 1 + map-set "takes" takes map-set "leaves" takes depth + map-set "size" size map-set
                        "inputs" inputs list-clone map-set "saved" saved map-set "worth" worth map-set best!
                    end
                end
            end
        end
        best
    end
end
compile-only

# {takes leaves size inputs} of each node; nil when the check does not know
# its effect.
[*, nodes:any | h:any] -> [* | list:any]
word known-nodes
    list-new let nodes h out in
        nodes list-length for i in
            nodes i list-get let n in
                h n n last-token ct-def-tokens-effect let takes leaves in
                    takes nil? if nil else
                        nodes i i 1 + list-slice list-new let one inputs in
                            inputs list-new one locals-read
                            map-new "takes" takes map-set "leaves" leaves map-set
                            "size" one tokens-in map-set "inputs" inputs map-set
                        end
                    end
                    out swap list-append drop
                end
            end
        end
        out
    end
end
compile-only

[* | node:any] -> [* | token:any]
word last-token dup "end" map-get if nip else drop "token" get end end
compile-only

# The locals the nodes read that are not in bound, each once.
[*, out:any, bound:any | nodes:any] -> [*]
word locals-read
    let out bound nodes in
        nodes list-length for i in
            nodes i list-get let n in
                n local-read let x in
                    x nil? not if bound x list-contains? out x list-contains? or not if out x list-append drop end end
                end
                bound n names-bound let inner in
                    n "children" map-get if out inner rot locals-read else drop end
                    n "parts" map-get if out inner rot locals-read else drop end
                end
            end
        end
    end
end
compile-only

# The local the node reads: `a`, or the p of `p.x@`; else nil.
[* | node:any] -> [* | name:any]
word local-read
    let n in
        n "op" get "local" string-equal? if n "name" get ret end
        n "op" get "call" string-equal? n "def" map-has? not and if
            n "token" get token-lexeme "." string-split dup list-length 1 > if 0 list-get ret end drop
        end
        nil
    end
end
compile-only

# ---- What is told

[*, size:any, whole:any | saved:any] -> [* | text:any]
word called-message
    let size whole saved in
        size int>string " tokens that are the body of '" string-append whole "def" get ct-def-name string-append
        "': call it (" string-append saved int>string string-append " tokens fewer)" string-append
    end
end
compile-only

[*, all:any | cut:any] -> [* | text:any]
word word-message
    let all cut in
        cut "inputs" get all 0 list-get with-kinds let inputs in
            cut "size" get int>string " tokens that are here " string-append all list-length int>string string-append
            " times: a word `" string-append
            cut "takes" get inputs cells-text string-append " -> " string-append
            cut "leaves" get list-new cells-text string-append
            "` saves " string-append cut "saved" get int>string string-append
        end
    end
end
compile-only

# n cells and the names as a side of an effect: `[*, any, a:any | p:P]`.
[*, n:int | names:any] -> [* | text:any]
word cells-text
    let n names in
        list-new let l in
            n for l "any" list-append drop end
            names list-length for i in
                names i list-get let name in l name name ":" string-contains? not if ":any" string-append end list-append drop end
            end
            l list-length 0 == if "[*]" ret end
            "[*" l list-length for i in
                i 1 + l list-length == if " | " else ", " end string-append l i list-get string-append
            end
            "]" string-append
        end
    end
end
compile-only

# As the blocks around the nodes declare them: `p:P`.
[*, names:any | one:any] -> [* | names:any]
word with-kinds
    dup "def" get ct-def-tree swap "nodes" get 0 list-get start-of list-new dup let names tree at around out in
        around tree at names-around
        list-new out!
        names list-length for i in out names i list-get around declared list-append drop end
        out
    end
end
compile-only

# The names of the blocks around the place, the outermost's first.
[*, out:any, nodes:any | at:any] -> [*]
word names-around
    let out nodes at in
        nodes list-length for i in
            nodes i list-get start-of at >= if break end
            i 1 + nodes list-length < and-if nodes i 1 + list-get start-of at <= end if continue end
            nodes i list-get let n in
                n "names" map-get if out swap list-extend drop else drop end
                n "children" map-get if out swap at names-around else drop end
                n "parts" map-get if out swap at names-around else drop end
            end
        end
    end
end
compile-only

[*, name:any | tokens:any] -> [* | name:any]
word declared
    let x l in
        l list-length for i in
            l l list-length 1 - i - list-get token-lexeme let y in
                y x string-equal? y x ":" string-append string-starts-with? or if y ret end
            end
        end
        x
    end
end
compile-only

# The warning at the place numbered at, the others related to it.
[*, c:any, all:any, text:any | at:any] -> [*]
word tell
    list-new let c all text at others in
        all list-length for i in
            all i list-get let one in
                one span let s in
                    i at != if others s list-append drop end
                    c "taken" get one "def" get ct-def-name s listed
                end
            end
        end
        "repeated" text all at list-get span "related" others map-set ct-lint-warn
    end
end
compile-only

# {file line column end_line end_column length} of the nodes.
[* | one:any] -> [* | place:any]
word span
    let one in
        one "nodes" get dup 0 list-get "token" get swap list-last last-token
        let a b in
            map-new "file" one "def" get ct-def-place "path" get map-set
            "line" a token-line map-set "column" a token-column map-set
            "end_line" b token-line map-set "end_column" b token-column b token-lexeme string-length + map-set
            # (what is underlined: all of one line, or the first token)
            dup "end_column" get a token-column - a token-line b token-line == not if drop a token-lexeme string-length end
            "length" swap map-set
        end
    end
end
compile-only

[*] -> [*]
word plugin-init "repeated" "run" ct-lint-define end
compile-only
