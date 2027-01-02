# `l2 db --diff OLD NEW [ARGS]` (a part of tools/l2/main.sl): two versions of a
# program run with the same input, and the first place where they do something
# different.
#
# Each runs under `l2 trace --no-times`, which writes every call of the words
# that both define: what a word was given and what it gave back.  The two lists
# are gone through side by side.  A call and its end are an item each (l2 trace
# writes them in one line when nothing was called between), and an address
# is not compared, only that there is one.
import str.sl
import strbuf.sl
import fs.sl
import process.sl
import dyn_arr.sl
import smap.sl
import lang/short_circuit.sl

const DF_SHOWN 3            # calls shown of each after the difference
const DF_DEPTH 20           # words shown that had not returned

# The words the file defines (one defined twice is there twice), and the files next to
# it that it imports.
[*, path:str, words:List(str) | seen:List(str)] -> [*, words:List(str) | seen:List(str)]
word df-words
    let path:str words:List(str) seen:List(str) in
        seen path strlist_contains? if words seen ret end
        seen path strlist_push seen!
        path file_read if 2drop words seen ret end
        lines let ls:List(str) in
            ls strlist_len for i in
                ls i strlist_get trim 2dup "#" starts_with? if 2drop continue end
                split_ws let ts:List(str) in
                    ts strlist_len 1 > if
                        ts 0 strlist_get "import" streq if
                            path path_dir ts 1 strlist_get path_join
                            2dup is_file? if words seen df-words seen! words! else 2drop end
                        else
                            0 while dup ts strlist_len 1 - < and-if ts over strlist_get "word" streq not end do 1 + end
                            let at in
                                at ts strlist_len 1 - < at 2 < and if
                                    ts at 1 + strlist_get let name:str in
                                        words name strlist_push words!
                                    end
                                end
                            end
                        end
                    end
                    ts strlist_free
                end
            end
        end
        words seen
    end
end

# The words that are in both lists, each once.
[*, a:List(str) | b:List(str)] -> [* | both:List(str)]
word df-both
    strlist_new 64 smap_new_borrowed let a:List(str) b:List(str) both:List(str) left:Map(str int) in
        b strlist_len for i in left b i strlist_get 1 smap_set left! end
        a strlist_len for i in
            # (1: in b, and not taken yet)
            left a i strlist_get smap_find drop if
                both a i strlist_get strlist_push both!
                left a i strlist_get 0 smap_set left!
            end
        end
        left smap_free
        both
    end
end

# Where the call in the line ends and its result begins (-1: not both in it):
# the first `) -> ` or `) threw ` outside a text.
[*, addr:ptr | len:int] -> [* | at:int]
word df-split
    0 0
    let a n i quoted in
        while i n < do
            a i + u8@
            let c in
                c '\\' == quoted and if 1 i+!
                elif c '"' == if quoted not quoted!
                elif c ')' == quoted not and if
                    a i + n i - 2dup ") -> " starts_with? -rot ") threw " starts_with? or if i 1 + ret end
                end
            end
            1 i+!
        end
        -1
    end
end

# Appends the text without its addresses (`0x7f...` is `0x`).
[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word df-plain
    0
    let sb a n i in
        while i n < do
            a i + n i - "0x" starts_with? if
                sb "0x" strbuf_append sb! 2 i+!
                while i n < and-if a i + u8@ hex_digit_value 0 >= end do 1 i+! end
            else sb a i + u8@ strbuf_append_char sb! 1 i+! end
        end
        sb
    end
end

# The trace's items: each call `>name(...)` and each end `<name -> ...`.
[*, text:ptr | len:int] -> [* | items:List(str)]
word df-items
    lines strlist_new
    let ls:List(str) items:List(str) in
        ls strlist_len for i in
            ls i strlist_get trim let line:str in
                line.len 0 == if continue end
                line df-split
                let at in
                    at 0 > if
                        items ">" line drop at str_cat strlist_push items!
                        line "(" index_of let name in
                            "<" line drop name str_cat let end_of:str in
                                items end_of line drop at + line.len at - str_cat strlist_push items!
                                end_of str_free
                            end
                        end
                    else
                        # (a call alone ends in `)`, an end does not begin with NAME( )
                        line " -> " index_of line " threw " index_of max 0 > and-if line "(" index_of dup 0 < swap line " " index_of > or end if
                            items "<" line str_cat strlist_push items!
                        else items ">" line str_cat strlist_push items! end
                    end
                end
            end
        end
        items
    end
end

[*, a:str | b:str] -> [* | bool]
word df-same?
    let a:str b:str in
        a b streq if 1 ret end
        64 strbuf_new a df-plain 64 strbuf_new b df-plain
        let x y in x strbuf_str y strbuf_str streq x strbuf_free y strbuf_free end
    end
end

# The item as it is shown.
[*, item:str | depth:int] -> [*]
word df-show
    let item:str depth in
        depth for "  " write_buf end
        item drop 1 + item.len 1 - puts
    end
end

# What the version did from its item number i on.
[*, title:str, items:List(str) | i:int] -> [*]
word df-side
    let title:str items:List(str) i in
        title write_buf
        i items strlist_len >= if "  (it calls none of these words any more)" puts ret end
        "" puts
        DF_SHOWN for k in i k + items strlist_len < if items i k + strlist_get 1 df-show end end
    end
end

# The calls open before the item number n: their numbers.
[*, items:List(str) | n:int] -> [* | open:List(int)]
word df-open
    16 da_new let items:List(str) n open:List(int) in
        n for i in
            items i strlist_get ">" starts_with? if open i da_push open!
            elif open da_len if open da_pop drop open! end
        end
        open
    end
end

# The first line in which the two texts differ, shown.
[*, a:str | b:str] -> [*]
word df-output
    lines -rot lines let bs:List(str) as_:List(str) in
        0 while dup as_ strlist_len bs strlist_len min < and-if as_ over strlist_get bs 3 pick strlist_get streq end do 1 + end
        let i in
            "The calls are the same, what is printed is not, from line " write_buf i 1 + int>str write_buf ":" puts
            "  old: " write_buf i as_ strlist_len < if as_ i strlist_get else "(nothing more)" end puts
            "  new: " write_buf i bs strlist_len < if bs i strlist_get else "(nothing more)" end puts
        end
    end
end

# Runs the program under l2 trace: its items, what it prints and its exit code.
[*, l2:str, dir:str, name:str, file:str, words:List(str), input:str | args:List(str)] -> [*, items:List(str), out:ptr, out_len:int | code:int]
word df-run
    let l2:str dir:str name:str file:str words:List(str) input:str args:List(str) in
        dir name path_join let log:str in
            l2 cmd_new "trace" cmd_arg "--no-times" cmd_arg "-o" cmd_arg log cmd_arg
            words strlist_len for i in words i strlist_get cmd_arg end
            "--" cmd_arg file cmd_arg
            args strlist_len for i in args i strlist_get cmd_arg end
            input.len if input cmd_stdin end
            cmd_output let out:str code in
                log file_read if 2drop "" end df-items out code
            end
        end
    end
end

# The two runs compared: 0 the same, 1 not.
[*, a:List(str), a_out:str, a_code:int, b:List(str), b_out:str | b_code:int] -> [* | code:int]
word df-compare
    let a:List(str) ao:str ac b:List(str) bo:str bc in
        a strlist_len b strlist_len
        let an bn in
            0 while dup an bn min < and-if a over strlist_get b 3 pick strlist_get df-same? end do 1 + end
            let i in
                i an != i bn != or if
                    a i df-open let open:List(int) in
                        0 i for k in a k strlist_get ">" starts_with? if 1 + end end
                        "The same up to call " write_buf int>str write_buf
                        open da_len if ", in:" else "." end puts
                        open da_len DF_DEPTH - 0 max let from in
                            open da_len from - for k in a open from k + da_get strlist_get k 1 + df-show end
                        end
                    end
                    "" puts
                    "old:" a i df-side "new:" b i df-side
                    1 ret
                end
                ao bo streq not if ao bo df-output 1 ret end
                ac bc != if
                    "The calls and what is printed are the same, the exit code is not: " write_buf ac int>str write_buf " and " write_buf bc int>str puts 1 ret
                end
                "Both do the same: " write_buf
                0 an for k in a k strlist_get ">" starts_with? if 1 + end end int>str write_buf " calls, the same output" puts
            end
        end
        0
    end
end

# Whether stdin is a terminal.
[*] -> [* | bool]
word df-terminal?
    64 alloc let buf in 0 0x5401 buf syscall.ioctl buf 64 free end 0 ==
end

# l2 db --diff: rest is OLD NEW [ARGS].
[*, l2:str | rest:List(str)] -> [* | code:int]
word df-main
    let l2:str rest:List(str) in
        rest strlist_len 2 < if "l2 db --diff OLD.sl NEW.sl [ARGS]: two versions of a program, and what both are given" eputs 2 ret end
        2 for i in
            rest i strlist_get is_file? not if "l2 db --diff: there is no file " rest i strlist_get str_cat eputs 2 ret end
        end
        rest 0 strlist_get strlist_new strlist_new df-words drop
        rest 1 strlist_get strlist_new strlist_new df-words drop
        let ow:List(str) nw:List(str) in
            ow nw df-both
            let words:List(str) in
                words strlist_len 0 == if "l2 db --diff: the two define no word of the same name" eputs 2 ret end
                strlist_new rest strlist_len 2 - for i in rest i 2 + strlist_get strlist_push end
                "/tmp/l2diff-" mkdtemp if 2drop drop "l2 db --diff: cannot make a directory in /tmp" eputs 2 ret end
                let args:List(str) dir:str in
                    # (input that is no terminal's goes to both)
                    ""
                    df-terminal? not if
                        2drop 0 fd_read_all let given:str err in
                            err if "l2 db --diff: standard input cannot be read: " ewrite_buf err strerror eputs given str_free dir rm_tree ignore 2 ret end
                            given
                        end
                    end
                    let input:str in
                        l2 dir "old" rest 0 strlist_get words input args df-run
                        l2 dir "new" rest 1 strlist_get words input args df-run
                        # (no list of its calls: it was not built, and the compiler has said why)
                        dir "old" path_join is_file? dir "new" path_join is_file? and if df-compare
                        else 2drop 2drop 2drop 2drop 2 end
                    end
                    dir rm_tree ignore
                end
            end
        end
    end
end
