# mux_layout - how the panes of a window share its place: a tree of rows and
# columns (`l2 mux`, libs/mux.sl)
#
#   pane mux_leaf let root:MuxNode in
#       root 0 0 24 80 mux_place
#       root MUX_COLUMNS -1 0 other mux_split     # leaf: side by side
#   end
#
# A node is a pane, or its kids one below the other (MUX_ROWS) or beside each
# other (MUX_COLUMNS) with one line between them for the border.  Nothing here
# knows what a pane is: a node has a cell for it.  Kids never have the kind of
# their parent, so the borders one can move are those one sees.

import stdlib.sl
import short_circuit.sl
import hma.sl
import dyn_arr.sl
import enum.sl
import str.sl
import strbuf.sl
import fmt.sl
import quot.sl

const MUX_PANE 0
const MUX_ROWS 1
const MUX_COLUMNS 2

struct MuxNode
    field kind i64
    field up MuxNode*
    field kids ptr              # a dyn_arr of MuxNode, 0 in a pane's
    field pane ptr
    field row i64
    field col i64
    field rows i64
    field cols i64
end

enum MuxLayout even_horizontal even_vertical main_horizontal main_vertical tiled end

#mux_leaf [* | pane:ptr] -> [* | n:MuxNode]
word mux_leaf
    let pane in
        MuxNode.size halloc dup MuxNode.size memzero as MuxNode let n:MuxNode in pane n.pane! n end
    end
end

#__mux_branch [* | kind:int] -> [* | n:MuxNode]
word __mux_branch
    let kind in 0 mux_leaf let n:MuxNode in kind n.kind! 4 da_new n.kids! n end end
end

#mux_kids [* | n:MuxNode] -> [* | count:int]
inline word mux_kids MuxNode.kids@ da_len end

#mux_kid [*, n:MuxNode | i:int] -> [* | kid:MuxNode]
inline word mux_kid swap MuxNode.kids@ swap da_get as MuxNode end

#mux_nodes_free [* | n:MuxNode] -> [*]
# The node and those in it (not the panes).
word mux_nodes_free
    let n:MuxNode in
        n.kids@ if n mux_kids for i in n i mux_kid mux_nodes_free end n.kids@ da_free end
        n hfree
    end
end

#mux_root [* | n:MuxNode] -> [* | root:MuxNode]
word mux_root let n:MuxNode in while n.up@ do n.up@ n! end n end end

#mux_leaves [*, n:MuxNode | list:ptr] -> [* | list:ptr]
# The panes in it put at the end of the dyn_arr, in reading order.
word mux_leaves
    let n:MuxNode list in
        n.kids@ if n mux_kids for i in n i mux_kid list mux_leaves list! end list else list n.pane@ da_push end
    end
end

#mux_leaf_of [*, n:MuxNode | pane:ptr] -> [* | leaf:MuxNode]
# The node of the pane, 0 when it is not in there.
word mux_leaf_of
    let n:MuxNode pane in
        n 0 == if 0 as MuxNode ret end
        n.kids@ 0 == if n.pane@ pane == if n else 0 as MuxNode end ret end
        n mux_kids for i in n i mux_kid pane mux_leaf_of dup if ret end drop end
        0 as MuxNode
    end
end

#__mux_long [*, n:MuxNode | kind:int] -> [* | size:int]
# Its size in the direction kids of that kind follow each other.
word __mux_long let n:MuxNode kind in kind MUX_ROWS == if n.rows@ else n.cols@ end end end

#__mux_long! [*, n:MuxNode, kind:int | size:int] -> [*]
word __mux_long! let n:MuxNode kind size in size kind MUX_ROWS == if n.rows! else n.cols! end end end

#mux_least [*, n:MuxNode | kind:int] -> [* | size:int]
# The least size it can have in that direction: one line for each pane.
word mux_least
    let n:MuxNode kind in
        n.kids@ 0 == if 1 ret end
        0 let sum in
            n mux_kids for i in
                n i mux_kid kind mux_least let k in n.kind@ kind == if sum k + sum! else sum k max sum! end end
            end
            n.kind@ kind == if sum n mux_kids 1 - + else sum end
        end
    end
end

#__mux_share [*, n:MuxNode | size:int] -> [*]
# The kids' sizes changed so that with their borders they take size: a line
# from or to each in turn.
word __mux_share
    let n:MuxNode size in
        n.kind@ n mux_kids let kind count in
            size count 1 - - let left in
                count for i in left n i mux_kid kind __mux_long - left! end
                begin
                    left 0 == if break end
                    0 let moved in
                        count for i in
                            n i mux_kid let k:MuxNode in
                                k kind __mux_long let now in
                                    left 0 > if
                                        k kind now 1 + __mux_long! left 1 - left! 1 moved!
                                    elif left 0 < now k kind mux_least > and if
                                        k kind now 1 - __mux_long! left 1 + left! 1 moved!
                                    end
                                end
                            end
                        end
                        # (no room for them all: some are cut)
                        moved 0 == if break end
                    end
                again
            end
        end
    end
end

#mux_place [*, n:MuxNode, row:int, col:int, rows:int | cols:int] -> [*]
# Gives it that place, and its kids theirs in it.
word mux_place
    let n:MuxNode row col rows cols in
        row n.row! col n.col! rows 1 max n.rows! cols 1 max n.cols!
        n.kids@ if
            n n n.kind@ __mux_long __mux_share
            n mux_kids for i in
                n i mux_kid let k:MuxNode in
                    n.kind@ MUX_ROWS == if
                        k row col k.rows@ n.cols@ mux_place row k.rows@ + 1 + row!
                    else
                        k row col n.rows@ k.cols@ mux_place col k.cols@ + 1 + col!
                    end
                end
            end
        end
    end
end

#__mux_again [* | n:MuxNode] -> [*]
# Its kids placed anew after their sizes changed.
word __mux_again let n:MuxNode in n n.row@ n.col@ n.rows@ n.cols@ mux_place end end

#__mux_index [* | n:MuxNode] -> [* | i:int]
# Which kid of its parent it is.
word __mux_index let n:MuxNode in n.up@ MuxNode.kids@ n da_find end end

#__mux_replace [*, n:MuxNode | new:MuxNode] -> [*]
# new where n was in the tree (n's parent, place).
word __mux_replace
    let n:MuxNode new:MuxNode in
        n.up@ let up:MuxNode in
            up new.up!
            up if up.kids@ new n __mux_index swap da_set_at end
            0 as MuxNode n.up!
            n.row@ new.row! n.col@ new.col! n.rows@ new.rows! n.cols@ new.cols!
        end
    end
end

#mux_split [*, n:MuxNode, kind:int, size:int, before:flag | pane:ptr] -> [* | leaf:MuxNode]
# Room for another pane at a node (a pane's, or a whole window's root), of
# that many lines or columns (-1: half): its node, 0 when there is no room.
word mux_split
    let n:MuxNode kind size before pane in
        n kind __mux_long let all in
            n kind mux_least let least in
                all least 2 + < if 0 as MuxNode ret end
                size 0 < if all 1 + 2 / 1 - size! end
                size 1 max all 1 - least - min size!
            end
            pane mux_leaf let leaf:MuxNode in
                leaf kind size __mux_long!
                n.kids@ and-if n.kind@ kind == end if
                    # (it becomes the first or the last kid of a root)
                    n leaf.up!
                    n all 1 - size - __mux_share
                    n.kids@ before if 0 else n mux_kids end leaf da_insert n.kids!
                    n __mux_again
                else
                    n.up@ let up:MuxNode in
                        up if up.kind@ kind != else 1 end if
                            kind __mux_branch up!
                            n up __mux_replace
                            up n.up! up.kids@ n da_push up.kids!
                        end
                        up leaf.up!
                        up.kids@ n __mux_index before if 0 else 1 end + leaf da_insert up.kids!
                        n kind all 1 - size - __mux_long!
                        up __mux_again
                    end
                end
                leaf
            end
        end
    end
end

#__mux_replace_kid [*, kid:MuxNode | n:MuxNode] -> [*]
# A kid of n where n was.
word __mux_replace_kid
    let kid:MuxNode n:MuxNode in
        n.up@ let up:MuxNode in
            up kid.up!
            up if up.kids@ kid n __mux_index swap da_set_at end
            0 as MuxNode n.up!
        end
        kid n.row@ n.col@ n.rows@ n.cols@ mux_place
    end
end

#__mux_join [* | n:MuxNode] -> [* | n:MuxNode]
# A branch in one of its own kind: its kids become that one's.  What is where
# it was: itself, or the first of them.
word __mux_join
    let n:MuxNode in
        n.up@ let up:MuxNode in
            n.kids@ up 0 != and if n.kind@ up.kind@ == else 0 end not if n ret end
            n __mux_index let i in
                up.kids@ i da_remove drop up.kids!
                n mux_kids for j in n j mux_kid let k:MuxNode in up k.up! up.kids@ i j + k da_insert up.kids! end end
                n.kids@ da_clear drop n mux_nodes_free
                up i mux_kid
            end
        end
    end
end

#mux_cut [* | leaf:MuxNode] -> [*, root:MuxNode | near:MuxNode]
# The pane's node taken away (and freed): the node before it, or the one
# after, gets its place.  The tree's root now, 0 when that was the last, and
# the node that got the place.
word mux_cut
    let leaf:MuxNode in
        leaf.up@ let up:MuxNode in
            up 0 == if leaf mux_nodes_free 0 as MuxNode 0 as MuxNode ret end
            leaf __mux_index let i in
                up.kids@ i da_remove drop up.kids!
                up i 1 - 0 max mux_kid let near:MuxNode in
                    near up.kind@ near up.kind@ __mux_long leaf up.kind@ __mux_long + 1 + __mux_long!
                    leaf mux_nodes_free
                    up mux_kids 1 == if
                        # one kid is no branch; its kids join those of the same kind above
                        near up __mux_replace_kid
                        up.kids@ da_clear drop up mux_nodes_free
                        near __mux_join near!
                    end
                    # (all of it: with a pane less there may be room again)
                    near mux_root let root:MuxNode in root __mux_again root end
                    near
                end
            end
        end
    end
end

#mux_border_move [*, n:MuxNode, i:int | by:int] -> [* | moved:int]
# The border after kid i of a branch, by lines down or to the right (negative:
# up, left), as far as the kids behind it can be made smaller.
word mux_border_move
    let n:MuxNode i by in
        n.kind@ by 0 < if by neg else by end let kind want in
            0 let got in
                # the kids that give way, the nearest first
                by 0 > if i 1 + else i end let j in
                    while got want < j 0 >= and j n mux_kids < and do
                        n j mux_kid let k:MuxNode in
                            k kind __mux_long k kind mux_least - want got - min 0 max let give in
                                k kind k kind __mux_long give - __mux_long! got give + got!
                            end
                        end
                        j by 0 > if 1 + else 1 - end j!
                    end
                end
                n by 0 > if i else i 1 + end mux_kid let k:MuxNode in k kind k kind __mux_long got + __mux_long! end
                n __mux_again
                by 0 < if got neg else got end
            end
        end
    end
end

#mux_resize [*, leaf:MuxNode, kind:int | by:int] -> [* | moved:int]
# The border of the pane in that direction (below it or right of it, else the
# one above or left of it) moved by lines: what tmux's resize-pane -D and -R
# do, -U and -L with a negative number.
word mux_resize
    let n:MuxNode kind by in
        while n.up@ and-if n.up@ MuxNode.kind@ kind != end do n.up@ n! end
        n.up@ let up:MuxNode in
            up 0 == if 0 ret end
            up n __mux_index up mux_kids 2 - min by mux_border_move
        end
    end
end

#mux_set_size [*, leaf:MuxNode, kind:int | size:int] -> [*]
# The pane made that size in the direction, if there is room.
word mux_set_size
    let n:MuxNode kind size in
        while n.up@ and-if n.up@ MuxNode.kind@ kind != end do n.up@ n! end
        n.up@ let up:MuxNode in
            up if
                n __mux_index let i in
                    size n kind __mux_long - let by in
                        i up mux_kids 1 - < if up i by else up i 1 - by neg end mux_border_move drop
                    end
                end
            end
        end
    end
end

#mux_at [*, n:MuxNode, row:int | col:int] -> [*, found:MuxNode | border:int]
# What is at the place: a pane's node and -1, or a branch and the number of
# the kid whose border after it is there; 0 -1 outside.
word mux_at
    let n:MuxNode row col in
        row n.row@ - n.rows@ u< col n.col@ - n.cols@ u< and not if 0 as MuxNode -1 ret end
        n.kids@ 0 == if n -1 ret end
        n mux_kids for i in
            n i mux_kid let k:MuxNode in
                n.kind@ MUX_ROWS == if row k.row@ k.rows@ + else col k.col@ k.cols@ + end - let past in
                    past 0 < if k row col mux_at ret end
                    past 0 == if n i ret end
                end
            end
        end
        0 as MuxNode -1
    end
end

#__mux_under [*, n:MuxNode | kid:MuxNode] -> [*]
# Another kid of a branch.
word __mux_under let n:MuxNode k:MuxNode in n k.up! n.kids@ k da_push n.kids! end end

#__mux_line [*, list:ptr, from:int, to:int | kind:int] -> [* | n:MuxNode]
# The panes from..to-1 of the list in a node of that kind (one alone is its
# own node).
word __mux_line
    let list from to kind in
        to from - 1 == if list from da_get mux_leaf ret end
        kind __mux_branch let n:MuxNode in
            to from - for i in list from i + da_get mux_leaf n swap __mux_under end
            n
        end
    end
end

#__mux_even [* | n:MuxNode] -> [*]
# Sizes that are the same, as far as they can be.
word __mux_even
    let n:MuxNode in
        n.kids@ if
            n n.kind@ __mux_long n mux_kids 1 - - n mux_kids / 1 max let each in
                n mux_kids for i in n i mux_kid n.kind@ each __mux_long! end
            end
        end
    end
end

#__mux_tiled [*, list:ptr, rows:int | cols:int] -> [* | n:MuxNode]
# Rows of as many panes each, the last row's as wide as they can be.
word __mux_tiled
    let list rows cols in
        list da_len 1 1 let n down across in
            while down across * n < do down 1 + down! down across * n < if across 1 + across! end end
            down 1 == if list 0 n MUX_COLUMNS __mux_line ret end
            MUX_ROWS __mux_branch let root:MuxNode in
                0 let from in
                    while from n < do
                        root list from from across + n min MUX_COLUMNS __mux_line __mux_under
                        from across + from!
                    end
                end
                root
            end
        end
    end
end

#mux_even [* | n:MuxNode] -> [*]
# The kids of a branch made as large as each other.
word mux_even let n:MuxNode in n __mux_even n __mux_again end end

#mux_layout [*, list:ptr, layout:MuxLayout, rows:int, cols:int, main_rows:int | main_cols:int] -> [* | root:MuxNode]
# A new tree of the panes in the dyn_arr, in one of tmux's layouts; the main
# pane of two of them is as large as told.
word mux_layout
    let list layout:MuxLayout rows cols main_rows main_cols in
        list da_len let n in
            n 1 == if list 0 1 MUX_ROWS __mux_line let root:MuxNode in root 0 0 rows cols mux_place root ret end end
            layout match
                [MuxLayout.even_horizontal] => list 0 n MUX_COLUMNS __mux_line
                [MuxLayout.even_vertical] => list 0 n MUX_ROWS __mux_line
                [MuxLayout.tiled] => list rows cols __mux_tiled
                [_] =>
                    layout MuxLayout.main_horizontal == if MUX_ROWS else MUX_COLUMNS end let kind in
                        kind __mux_branch let root:MuxNode in
                            root list 0 1 kind __mux_line __mux_under
                            root list 1 n kind MUX_ROWS == if MUX_COLUMNS else MUX_ROWS end __mux_line __mux_under
                            root
                        end
                    end
            end let root:MuxNode in
                rows root.rows! cols root.cols!
                layout MuxLayout.main_horizontal == layout MuxLayout.main_vertical == or if
                    root root.kind@ __mux_long let all in
                        layout MuxLayout.main_horizontal == if main_rows else main_cols end 1 max all 2 - min 1 max let size in
                            root 0 mux_kid root.kind@ size __mux_long!
                            root 1 mux_kid root.kind@ all size - 1 - __mux_long!
                        end
                    end
                    root 1 mux_kid let rest:MuxNode in
                        root.kind@ MUX_ROWS == if cols rest.cols! else rows rest.rows! end
                        rest __mux_even
                    end
                else
                    root __mux_even
                    root mux_kids for i in root i mux_kid let k:MuxNode in root.kind@ MUX_ROWS == if cols k.cols! end k __mux_even end end
                end
                root 0 0 rows cols mux_place
                root
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  A layout as text, as tmux writes it
#
#  CHECKSUM,COLSxROWS,COL,ROW,PANE for a pane alone, and in place of its number
#  {A,B,...} for what is side by side, [A,B,...] for what is one under the
#  other.  Written by hand it may be without the checksum, the places and the
#  numbers, and the sizes only say how large each is beside the others:
#  `3x1{2x1,1x2[1x1,1x1]}`.
# ---------------------------------------------------------------------------

const __DEEPEST 64              # so many layouts in each other at most

#__layout_put [*, sb:ptr, n:MuxNode | id:Quot] -> [* | sb:ptr]
word __layout_put
    let sb n:MuxNode id in
        sb n.cols@ strbuf_append_int 'x' strbuf_append_char n.rows@ strbuf_append_int
        ',' strbuf_append_char n.col@ strbuf_append_int ',' strbuf_append_char n.row@ strbuf_append_int sb!
        n.kids@ 0 == if sb ',' strbuf_append_char n.pane@ id qcall strbuf_append_int ret end
        n.kind@ MUX_COLUMNS == if '{' '}' else '[' ']' end let from to in
            sb from strbuf_append_char sb!
            n mux_kids for i in
                i if sb ',' strbuf_append_char sb! end
                sb n i mux_kid id __layout_put sb!
            end
            sb to strbuf_append_char
        end
    end
end

#__layout_sum [* | text:str] -> [* | sum:int]
word __layout_sum
    0 let text:str sum in
        text.len for i in
            sum 1 shr sum 1 band 15 shl + text.ptr i + u8@ + 0xffff band sum!
        end
        sum
    end
end

#mux_layout_text [*, n:MuxNode | id:Quot] -> [* | text:str]
# The layout (a new string); id gives a pane's number: [pane:ptr -> n:int].
word mux_layout_text
    let n:MuxNode id in
        128 strbuf_new n id __layout_put strbuf_detach let text:str in
            text text __layout_sum -rot "%04x,%s" sprintf text str_free
        end
    end
end

#__past [*, s:str | n:int] -> [* | rest:str]
word __past let s:str n in s.ptr n + s.len n - end end

#__layout_number [* | s:str] -> [*, rest:str | n:int]
# The number at its start, 0: none that a size could be.
word __layout_number
    let s:str in
        0 let n in
            while s.len 0 > if s.ptr u8@ '0' - 10 u< n 10000 < and else 0 end do n 10 * s.ptr u8@ '0' - + n! s 1 __past s! end
            s n 10000 <= if n else 0 end
        end
    end
end

#__layout_size [* | s:str] -> [*, rest:str, cols:int | rows:int]
# `COLSxROWS` at its start, 0 0: there is none.
word __layout_size
    __layout_number let s:str cols in
        cols 0 > s.len 0 > and if s.ptr u8@ 'x' == else 0 end not if s 0 0 ret end
        s 1 __past __layout_number let rows in cols rows rows 0 == if nip 0 swap end end
    end
end

#__layout_skip [* | s:str] -> [* | rest:str]
# Without `,NUMBER` at its start, unless that is the next one's size.
word __layout_skip
    let s:str in
        s.len 2 < if s ret end
        s.ptr u8@ ',' != if s ret end
        1 let at in
            while at s.len < if s.ptr at + u8@ '0' - 10 u< else 0 end do at 1 + at! end
            at 1 == if s ret end
            at s.len < if s.ptr at + u8@ 'x' == if s ret end end
            s at __past
        end
    end
end

#__layout_read [*, s:str | deep:int] -> [*, rest:str | n:MuxNode]
# A layout at its start (its panes' nodes have none yet), 0: it is none.
word __layout_read
    let s:str deep in
        deep __DEEPEST > if s 0 as MuxNode ret end
        s __layout_size let rest:str cols rows in
            rows 0 == if s 0 as MuxNode ret end
            # (its place and, for a pane, its number)
            3 for rest __layout_skip rest! end
            0 let kind in
                rest.len if rest.ptr u8@ let c_ in c_ '{' == if MUX_COLUMNS kind! elif c_ '[' == if MUX_ROWS kind! end end end
                kind if kind __mux_branch else 0 mux_leaf end let n:MuxNode in
                    rows n.rows! cols n.cols!
                    kind 0 == if rest n ret end
                    begin
                        rest 1 __past deep 1 + __layout_read let more:str kid:MuxNode in
                            more rest!
                            kid 0 == if n mux_nodes_free s 0 as MuxNode ret end
                            # (kids of its own kind are its kids)
                            kid.kids@ 0 != kid.kind@ kind == and if
                                kid mux_kids for i in n kid i mux_kid __mux_under end
                                kid.kids@ da_free kid hfree
                            else n kid __mux_under end
                        end
                        rest.len 0 == if n mux_nodes_free s 0 as MuxNode ret end
                        rest.ptr u8@ let c_ in
                            c_ ',' == if continue end
                            c_ kind MUX_COLUMNS == if '}' else ']' end == n mux_kids 1 > and if break end
                            n mux_nodes_free s 0 as MuxNode ret
                        end
                    again
                    rest 1 __past n
                end
            end
        end
    end
end

#__layout_scale [*, n:MuxNode, rows:int | cols:int] -> [*]
# Its size, and its kids' as large beside each other as they were.
word __layout_scale
    let n:MuxNode rows cols in
        rows n.rows! cols n.cols!
        n.kids@ 0 == if ret end
        n.kind@ n mux_kids 0 let kind count sum in
            count for i in n i mux_kid kind __mux_long sum + sum! end
            n kind __mux_long count 1 - - count max sum let left of in
                count for i in
                    n i mux_kid let k:MuxNode in
                        k kind __mux_long let was in
                            was left * of / 1 max let now in
                                was of - neg of! left now - 0 max left!
                                of 0 <= if 1 of! end
                                kind MUX_ROWS == if k now cols else k rows now end __layout_scale
                            end
                        end
                    end
                end
            end
        end
    end
end

#__layout_fill [*, n:MuxNode, panes:ptr | at:int] -> [* | at:int]
# The panes put into its nodes, in turn; at counts on when there are none left.
word __layout_fill
    let n:MuxNode panes at in
        n.kids@ 0 == if at panes da_len < if panes at da_get n.pane! end at 1 + ret end
        n mux_kids for i in n i mux_kid panes at __layout_fill at! end
        at
    end
end

#mux_layout_read [*, text:str, panes:ptr, rows:int | cols:int] -> [*, root:MuxNode | count:int]
# A new tree of the panes in the dyn_arr, laid out as the text says, in that
# size.  0 and for how many panes it is, when that is another number; 0 -1 when
# it is no layout.
word mux_layout_read
    let text:str panes rows cols in
        # (a checksum is not looked at: a text changed by hand is as good)
        text ',' index_of_byte let at in
            at 4 == if text.ptr 4 'x' index_of_byte 0 < if text 5 __past text! end end
        end
        text 0 __layout_read let rest:str root:MuxNode in
            root 0 == if 0 as MuxNode -1 ret end
            rest.len if root mux_nodes_free 0 as MuxNode -1 ret end
            root panes 0 __layout_fill let count in
                count panes da_len != if root mux_nodes_free 0 as MuxNode count ret end
                root rows cols __layout_scale
                root 0 0 rows cols mux_place
                root count
            end
        end
    end
end
