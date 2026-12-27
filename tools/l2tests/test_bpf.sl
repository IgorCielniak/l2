# BPF programs written in L2 (libs/bpf.sl, bpf_code.sl, bpf_net.sl): random words
# that give the same as BPF as they do in a program, maps, what is refused and
# where, what is made of the kernel's refusals; and, when L2_BPF_KERNEL names a
# kernel's image (a vmlinuz with BPF, BTF and tracefs), the real thing in a machine
# of its own (qemu, 384 MB).
#
#   selfhost/l2s tools/l2tests/test_bpf.sl -o build/l2tests/test_bpf
#   build/l2tests/test_bpf
#
# No other test asks this machine's kernel for anything: bpf_run.sl runs the
# instructions.  L2_BPF_SEEDS=N: so many rounds of random words (3).

import ./tools_support.sl
import fmt.sl
import fs.sl
import process.sl
import str.sl
import strbuf.sl
import ./bpf_words.sl
import ../../libs/bpf.sl


#compiled [*, name:str, text:str | options:str] -> [* | path:str]
# Compiles a program that has the libraries and the interpreter; the test fails
# when that does.
word compiled
    let name:str text:str options:str in
        name ".sl" str_cat "import tools/l2tests/bpf_run.sl\n" text str_cat write-scratch let src:str in
            l2s src.ptr src.len cmd_arg options args "-o" cmd_arg name scratch-path cmd_arg run
            code 0 != if err+out fail-test end
        end
        name scratch-path
    end
end

#err+out [*] -> [* | s:str]
word err+out out+err end

#said [*, name:str, text:str | expected:str] -> [*]
# Runs the program: it ends well and writes that.
word said
    let name:str text:str expected:str in
        name text "" compiled prog run
        err+out expected assert-str= code 0 assert=
    end
end

#refused [*, name:str, body:str, line:int | why:str] -> [*]
# A BPF program with this body is an error at that line of the file, and says why.
word refused
    let name:str body:str line why:str in
        name ".sl" str_cat
        "import libs/bpf.sl\nimport gvars.sl\nbpf-map m hash u32 int 8\nglobal g\nstruct Odd field a u8 field b u32 end\n\n"
        body str_cat "\nword main p_bpf drop 0 end\n" str_cat write-scratch let src:str in
            l2s src.ptr src.len cmd_arg "--check" args run
            code 1 assert=
            err "bpf-not-allowed" assert-contains
            err why assert-contains
            err name line "%s.sl:%d:" sprintf assert-contains
        end
    end
end

# ---- The same as in a program ------------------------------------------------------

const COMPARED "#compared [*, f:WordAddr, p:BpfProg | nr:int] -> [* | bad:flag]
word compared
    let f p nr in
        64 alloc let c in
            12 for k in
                8 for i in c i cells + k 1 + i 7 * 3 + * k 5 % 13 * shl k 2 % if neg end ! end
                k 3 == if c 64 memzero end
                c f call c p bpf_run let x y in
                    x y != if nr k x y \"f%d with %d: %d as a word, %d as BPF\" sprintf 2dup puts str_free 1 ret end
                end
            end
            c 64 free
        end
    end
    0
end
"

test "random words give the same as BPF"
    "L2_BPF_SEEDS" getenv if parse_int drop else 2drop 3 end for i in
        "words" COMPARED i 1 + 60 bpf_words str_cat "" compiled prog run
        code 0 != if i 1 + out "seed %d:\n%s" sprintf fail-test end
    end
end

test "arithmetic at its edges"
    "edges" "#d [* | c:ptr] -> [* | n:int]
word d let c in c @ c 8 + @ / end end bpf-program \"raw_tracepoint/x\"
#m [* | c:ptr] -> [* | n:int]
word m let c in c @ c 8 + @ % end end bpf-program \"raw_tracepoint/x\"
#ud [* | c:ptr] -> [* | n:int]
word ud let c in c @ c 8 + @ u/ end end bpf-program \"raw_tracepoint/x\"
#z [* | c:ptr] -> [* | n:int]
word z @ 0 / end bpf-program \"raw_tracepoint/x\"
#s [* | c:ptr] -> [* | n:int]
word s let c in c @ c 8 + @ shl c @ 67 shr + end end bpf-program \"raw_tracepoint/x\"
#show [*, c:ptr, a:int | b:int] -> [*]
word show
    let c a b in
        c a ! c 8 + b !
        c d_bpf bpf_run c m_bpf bpf_run c ud_bpf bpf_run c z_bpf bpf_run c s_bpf bpf_run
        \"%d %d %d %d %d\" sprintf 2dup puts str_free
    end
end
word main
    16 alloc let c in
        c 7 2 show c -7 2 show c 7 0 show c 9 65 show
        c 16 free
    end
    0
end\n" "3 1 3 0 28
-3 -1 9223372036854775804 0 2305843009213693923
0 7 0 0 7
0 9 0 0 19\n" said
end

# ---- Maps -------------------------------------------------------------------------------

test "a map in a BPF program: bpf_add_at, bpf_at, bpf_put, bpf_find, bpf_delete"
    "maps" "struct Both field a int field b int end
bpf-map ints hash u32 int 2
bpf-map boths hash int Both 8
bpf-map slots array int 4
#add [* | c:ptr] -> [* | n:int]
word add @ let k in 5 &k ints bpf_add_at end 0 end bpf-program \"raw_tracepoint/x\"
#both [* | c:ptr] -> [* | n:int]
word both
    @ let k in
        &k boths bpf_at dup if let v in v Both.b.addr k atomic_add drop v Both.a@ 1 + v swap Both.a! end 1 else end
    end
end bpf-program \"raw_tracepoint/x\"
#put [* | c:ptr] -> [* | n:int]
word put
    @ let k in
        Both.size alloc let v:Both in
            7 v.a! k v.b!
            &k v boths bpf_put
            &k v boths 1 bpf_update +
        end
        &k boths bpf_find dup if Both.b@ else drop -1 end 100 * +
        &k boths bpf_delete +
        &k boths bpf_find 0 == +
    end
end bpf-program \"raw_tracepoint/x\"
#cell [* | c:ptr] -> [* | n:int]
word cell @ let k in 3 &k slots bpf_add_at end 0 end bpf-program \"raw_tracepoint/x\"
#run1 [*, x:int | p:BpfProg] -> [*]
word run1 let x p in 0 let c in x c! &c p bpf_run puti 32 putc end end end
word main
    1 add_bpf run1 1 add_bpf run1 2 add_bpf run1 3 add_bpf run1 3 add_bpf run1
    1 let k in &k ints fake_find @ puti cr end
    3 let k in &k ints fake_find as int puti cr end
    ints BpfMap.index@ let k in &k bpf_lost_counts fake_find @ puti cr end
    6 both_bpf run1 6 both_bpf run1
    6 let k in &k boths fake_find let v:Both in v.a@ puti 32 putc v.b@ puti cr end end
    9 put_bpf run1 cr
    2 cell_bpf run1 2 cell_bpf run1 9 cell_bpf run1
    2 let k in &k slots fake_find @ puti cr end
    0
end\n" "0 0 0 0 0 10\n0\n2\n1 1 2 12\n884 \n0 0 0 6\n" said
end

test "loops, words in words, locals, the return stack"
    "loops" "#sum [*, n:int | c:ptr] -> [* | s:int]
word sum
    let n c in 0 let s in
        n 20 min for i in
            i 13 == if break end
            i 3 % 1 == if continue end
            s i c @ + + s!
        end
        s 1000 > if 1000 ret end
        s
    end end
end
#p [* | c:ptr] -> [* | n:int]
word p
    let c in c 8 + @ c sum 3 c sum >r 10 * r> + 0 for 7 + end 2 for 1 + end end
end bpf-program \"raw_tracepoint/x\"
word main
    16 alloc let c in
        4 for i in c i 2 * ! c 8 + i 9 * ! c p puti 32 putc c p_bpf bpf_run puti cr end
        c 16 free
    end
    0
end\n" "4 4\n368 368\n932 932\n1116 1116\n" said
end

# ---- What a BPF program cannot do ------------------------------------------------------------

test "what is not allowed is an error at its line"
    "text" "#p [* | c:ptr] -> [* | n:int]\nword p\n    drop \"abc\" nip\nend bpf-program \"kprobe/f\"" 9 "a text or a float" refused
    "global" "#p [* | c:ptr] -> [* | n:int]\nword p\n    drop\n    g @\nend bpf-program \"kprobe/f\"" 10 "`g` is written in assembly" refused
    "call" "#p [* | c:ptr] -> [* | n:int]\nword p\n    dup call\nend bpf-program \"kprobe/f\"" 9 "calls an address" refused
    "sys" "#p [* | c:ptr] -> [* | n:int]\nword p drop\n    39 syscall0\nend bpf-program \"kprobe/f\"" 9 "is a system call" refused
    "again" "#dn [* | n:int] -> [* | m:int]\nword dn dup 0 > if 1 - dn end end\n#p [* | c:ptr] -> [* | n:int]\nword p\n    @ dn\nend bpf-program \"kprobe/f\"" 8 "calls itself" refused
    "room" "#p [* | c:ptr] -> [* | n:int]\nword p\n    @ alloc @\nend bpf-program \"kprobe/f\"" 9 "known at compile time" refused
    "large" "#p [* | c:ptr] -> [* | n:int]\nword p\n    drop 300 alloc @\n    300 alloc @ +\nend bpf-program \"kprobe/f\"" 10 "512 bytes of stack" refused
    "gpl" "#p [* | c:ptr] -> [* | n:int]\nword p\n    drop 8 alloc dup 8 0 bpf_read_kernel drop @\nend bpf-program \"kprobe/f\"" 9 "bpf-license \"GPL\"" refused
    "odd" "#p [* | c:ptr] -> [* | n:int]\nword p\n    drop 8 alloc\n    Odd.b@\nend bpf-program \"kprobe/f\"" 10 "not at a multiple of its size" refused
    "two" "#p [* | c:ptr] -> [*, n:ptr | m:ptr]\nword p\n    dup\nend bpf-program \"kprobe/f\"" 9 "leaves 2 cells" refused
    "pick" "#p [* | c:ptr] -> [* | n:int]\nword p\n    drop 1 2 1 pick drop drop\nend bpf-program \"kprobe/f\"" 9 "name the values with let" refused
    "match" "#p [* | c:ptr] -> [* | n:int]\nword p\n    @ match\n    [1] => 5 [_] => 6 end\nend bpf-program \"kprobe/f\"" 9 "write if and elif" refused
    "map" "#p [* | c:ptr] -> [* | n:int]\nword p\n    @ let k in &k k bpf_at end\nend bpf-program \"kprobe/f\"" 9 "needs the map's name" refused
end

test "an error in a word that a BPF program calls names both"
    "inner" "word deep drop get_addr end\n#p [* | c:ptr] -> [* | n:int]\nword p\n    deep\nend bpf-program \"kprobe/f\"" 7 "the BPF program 'p': `get_addr` is written in assembly" refused
end

#form [*, text:str | why:str] -> [*]
# The text is an error of the forms' own.
word form
    let text:str why:str in
        "form.sl" "import libs/bpf.sl\n" text str_cat "\nword main 0 end\n" str_cat write-scratch let src:str in
            l2s src.ptr src.len cmd_arg "--check" args run
            code 1 assert= err "bpf-invalid" assert-contains err why assert-contains
        end
    end
end

test "maps and places that do not exist"
    "bpf-map a tree u32 int 5" "is no kind of map" form
    "bpf-map a hash Nothing int 5" "is no type of a map" form
    "bpf-map a hash u32 int many" "how many entries" form
    "bpf-map a ring 5000" "a power of 2" form
    "word a end bpf-program \"somewhere/x\"" "tracepoint/GROUP/NAME" form
    "word a end bpf-program open" "a text in quotes" form
end

# ---- What the kernel says --------------------------------------------------------------------------

test "the kernel's refusal, in plain words and with the line"
    "why" "bpf-map m hash u32 int 8
#p [* | c:ptr] -> [* | n:int]
word p
    drop 1 let k in
        &k m bpf_find
        @
    end
end bpf-program \"raw_tracepoint/x\"
word main
    # (the log of a real kernel, 6.12)
    p_bpf -13 \"0: R1=ctx() R10=fp0
; no source line
0: (b7) r6 = 1                        ; R6_w=1
1: (7b) *(u64 *)(r10 -8) = r6         ; R6_w=1 R10=fp0 fp-8_w=1
2: (18) r1 = 0xffff9d0b41e1e000       ; R1_w=map_ptr(map=m,ks=4,vs=8)
4: (bf) r2 = r10                      ; R2_w=fp0 R10=fp0
5: (07) r2 += -8                      ; R2_w=fp-8
6: (85) call bpf_map_lookup_elem#1    ; R0=map_value_or_null(id=1,map=m,ks=4,vs=8)
7: (79) r1 = *(u64 *)(r0 +0)
R0 invalid mem access 'map_value_or_null'
processed 7 insns (limit 1000000) max_states_per_insn 0 total_states 0 peak_states 0 mark_read 0
\" _bpf_refused
    bpf_error write_buf
    # one it says before it looks at any instruction
    p_bpf -22 \"back-edge from insn 6 to 4\\nprocessed 0 insns\\n\" _bpf_refused
    bpf_error write_buf
    # and one that says nothing
    p_bpf -1 \"\" _bpf_refused
    bpf_error write_buf
    0
end\n" "" compiled prog run
    out "the kernel refuses the BPF program 'p': R0 invalid mem access 'map_value_or_null'\n  --> " assert-contains
    out "why.sl:8 (in p)\n  = what bpf_find or bpf_at gave is used before" assert-contains
    out "\n  = the instruction: 7: (79) r1 = *(u64 *)(r0 +0)" assert-contains
    out "'p': back-edge from insn 6 to 4\n  --> " assert-contains
    out "why.sl:7 (in p)\n  = the kernel cannot see that the loop ends" assert-contains
    out "'p': that needs root" assert-contains
end

test "a program that does not use its BPF programs is not larger for them"
    2 for i in
        "size.sl" i if "import libs/bpf_net.sl\n" else "import stdlib.sl\n" end "word main 0 end\n" str_cat write-scratch let src:str in
            l2s src.ptr src.len cmd_arg "-o" cmd_arg "size" scratch-path cmd_arg run code 0 assert=
        end
        "size" scratch-path file_size
    end
    # (the names of the two in the symbol table)
    swap - 128 assert<
end

# ---- The real thing ------------------------------------------------------------------------------------

#packed [*, sb:ptr, name:str | file:str] -> [* | sb:ptr]
# One more file of a cpio archive (the form initramfs has: "newc"); no file: the end.
word packed
    let sb name:str file:str in
        file.len if file file_read not if "cannot read it" fail-test end else "" end let data:str in
            sb "070701" strbuf_append
            0 file.len if 33261 else 0 end 0 0 1 0 data.len 0 0 0 0 name.len 1 + 0
            "%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x%08x" strbuf_printf
            name strbuf_append 0 strbuf_append_char dup strbuf_len 3 + -4 band 0 strbuf_pad_to
            data strbuf_append dup strbuf_len 3 + -4 band 0 strbuf_pad_to
            file.len if data str_free end
        end
    end
end

@timeout 600000
test "in a real kernel: three proofs, rings, probes, cgroups, a full map, kill -9"
    "L2_BPF_KERNEL" getenv not if 2drop "set L2_BPF_KERNEL to a vmlinuz (6.6 or later) to try it in a real kernel, in qemu" skip-test end let kernel:str in
        "qemu-system-x86_64" have? not if "no qemu-system-x86_64" skip-test end
        l2s "tools/l2tests/bpf_guest.sl -o" args "init" scratch-path cmd_arg run code 0 != if err+out fail-test end
        1048576 strbuf_new "init" "init" scratch-path packed "TRAILER!!!" "" packed let sb in
            "initrd" scratch-path sb strbuf_str file_write 0 < if "cannot write the archive" fail-test end
            sb strbuf_free
        end
        "qemu-system-x86_64" cmd_new "-accel tcg,tb-size=64 -cpu max -smp 2 -m 384 -nographic -no-reboot -nic none -kernel" args
        kernel cmd_arg "-initrd" cmd_arg "initrd" scratch-path cmd_arg
        "-append" cmd_arg "console=ttyS0 quiet panic=-1" cmd_arg 600000 cmd_timeout run
        out "BAD" contains? out "Kernel panic" contains? or if out fail-test end
        "calls|net sender|net receiver|net quiet|net forgotten|refused not_tested|refused too_far|refused no_end|refused no_field|refused a_number|loaded in another process|gone after kill -9|ring|ring one|kretprobe|cgroup|full|lost|top server|top client|top talkers|top quiet|top room again|top ended|top ended once|top all counted" '|' split_char let names in
            names strlist_len for i in out names i strlist_get "ok %s" sprintf assert-contains end
            names strlist_free
        end
        out "guest done" assert-contains
    end
end
