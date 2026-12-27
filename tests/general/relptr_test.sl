# relptr.sl: fields of every form, a block saved, mapped at another address
# and used, the refusals of files that do not fit, and damaged ones checked.
import stdlib.sl
import float.sl
import fs.sl
import gvars.sl
import relptr.sl

kind Fd int
struct Item field a i32 field b f32 end
relative struct Label field text rel str field n i64 end
relative struct Node
    field id i64
    field left rel Node
    field right rel Node
    field far rel64 Late
    field kids rel Node 3
    field label Label                   # a relative struct in it
    field two Label 2
    field items rels Item
    field labels rels Label
    field nums rels f32
    field one rel u16
    field names rel str 2
    field fd Fd
end
# (named above before it is defined)
relative struct Late field back rel Node field v u8 end
# (its first field can point to itself: that is not nil)
relative struct Ring field next rel Ring field v i64 end

word show puti " " write_buf end
word name_of let n:Node in n.label.text@ write_buf " " write_buf end end

#fill [* | b:RelBlock] -> [* | root:Node]
word fill
    let b in
        b Node.new_in b Node.new_in b Late.new_in let n:Node m:Node late:Late in
            n.left@ show n.far@ show n.items@ show show n.label.text@ show show n.one@ as int puti cr
            1 n.id!  2 m.id!  m n.left!  n m.right!  n n.right!
            late n.far!  n late.back!  200 late.v!
            2 m n.kids![]  0 n n.kids![]
            b "root" rel_str n.label.text!  b "leaf" rel_str m.label.text!
            n 1 Node.two[] b "second" rel_str Label.text!
            b 3 Item.size * rel_alloc as Item let items in
                3 for i in items i Item.[] i 5 * Item.a! end
                items 3 n.items!
            end
            b 2 Label.array_in let labels in
                labels 1 Label.[] b "in an array" rel_str Label.text!
                labels 2 n.labels!
            end
            b 8 rel_alloc dup 1.5 f32! dup 4 + 2.5 f32! 2 n.nums!
            b 2 rel_alloc dup 65535 u16! n.one!
            1 b "name 1" rel_str n.names![]
            7 as Fd n.fd!
            n
        end
    end
end

#read_it [* | n:Node] -> [*]
word read_it
    let n:Node in
        n.id@ show n.left@ Node.id@ show n.left@ Node.right@ Node.id@ show n.right@ n == show n.left@ Node.left@ show
        n.far@ Late.back@ n == show n.far@ Late.v@ puti cr
        n name_of n.left@ name_of n 1 Node.two[] Label.text@ write_buf cr
        0 n.kids@[] n == show 1 n.kids@[] show 2 n.kids@[] Node.id@ puti cr
        n.items@ let a k in k show k for i in a i Item.[] Item.a@ show end cr end
        n.labels@ let a k in k show a Label.text@ nip show a 1 Label.[] Label.text@ puts end
        n.nums@ let a k in k show a f32@ 1.5 == show a 4 + f32@ 2.5 == show end
        n.one@ u16@ show 0 n.names@[] nip show 1 n.names@[] write_buf " " write_buf n.fd@ as int puti cr
    end
end

#refused [* | m:RelFile] -> [*]
word refused dup rel_error puts rel_close end

#files [*, b:RelBlock | root:Node] -> [*]
word files
    "/tmp/relptr_test." temp_file syscall.close drop let b root path:str in
        b root 3 path Node.save puti cr
        path 3 Node.open let m in
            m Node.root read_it
            m rel_sum_ok? show m Node.verify puti cr
            m rel_close
        end
        path 3 Node.open_checked dup 0 > puti cr rel_close
        # (another version, another struct, no such file)
        path 4 Node.open refused
        path 3 Late.open refused
        55 "/nonexistent/x" 3 Node.open refused puti cr
        "/tmp" 3 Node.open refused
        # (cut short, no such file at all, damaged)
        b root 3 Node.seal let all:str in
            path all.ptr all.len 8 - file_write ignore  path 3 Node.open refused
            path all.ptr 60 file_write ignore  path 3 Node.open refused
            path "" file_write ignore  path 3 Node.open refused
            all str_copy let cut:str in
                path cut.ptr 1 + cut.len 1 - file_write ignore  path 3 Node.open refused
                cut.ptr 64 + 9 u8!  path cut file_write ignore
                path 3 Node.open dup 0 > show rel_close
                path 3 Node.open_checked refused
                cut str_free
            end
        end
        path unlink drop
        path str_free
    end
end

#rings [* | b:RelBlock] -> [*]
word rings
    let b in
        b Ring.new_in b Ring.new_in let r:Ring q:Ring in
            r.next@ show  r r.next!  r.next@ r == show
            q r.next!  r q.next!  r.next@ Ring.next@ r == show  0 as Ring r.next!  r.next@ as int puti cr
        end
    end
end

global seed
#random [* | n:int] -> [* | x:int]
word random seed @ 25214903917 * 11 + 0xffffffffffff band dup seed! 16 shr swap % end
wrapping

#reach [*, n:Node | deep:int] -> [* | sum:int]
# Reads all that can be reached in a few steps.
word reach
    0 let n:Node deep sum in
        n not deep 0 == or if 0 ret end
        n.id@ n.left@ deep 1 - reach + n.right@ deep 1 - reach + sum!
        n.far@ dup if Late.back@ deep 1 - reach end sum + sum!
        3 for i in i n.kids@[] deep 1 - reach sum + sum! end
        n.label.text@ for i in dup i + u8@ sum + sum! end drop
        n.items@ for i in dup i Item.[] Item.a@ sum + sum! end drop
        n.labels@ for i in dup i Label.[] Label.text@ for i in dup i + u8@ sum + sum! end drop end drop
        n.one@ dup if u16@ end sum + sum!
        sum
    end
end
wrapping

#damaged [*, addr:ptr | len:int] -> [*]
# The file with some bytes changed, at the end of a page nothing follows:
# what the check lets through is read without a fault.
word damaged
    let a n in
        n 4095 + -4096 band let room in
            0 room 4096 + 3 34 -1 0 mmap let page in
                page room + 4096 munmap drop
                page room + n - 0 0 let at good bad in
                    3000 for
                        at a n memcpy 2drop
                        3 random 1 + for at n 64 - random 64 + + 3 random if 256 random else 0 end u8! end
                        at n 3 Node.at let m in
                            m 0 < if bad 1 + bad!
                            elif m Node.verify if good 1 + good! m Node.root 4 reach drop
                            else bad 1 + bad! end
                        end
                    end
                    # (both happen, and often)
                    good 300 > show bad 300 > puti cr
                end
                page room munmap drop
            end
        end
    end
end

word main
    1 20 shl rel_new let b in
        b fill let root in
            root read_it
            b root files
            b root 3 Node.seal damaged
        end
        b rings
        b rel_len 8 % puti cr
        b rel_free
    end
    0
end
