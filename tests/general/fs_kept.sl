# What a file keeps when it is written anew, and what a program without its
# standard descriptors, or without room for one more, still does right.
import stdlib.sl
import str.sl
import fs.sl
import text.sl
import process.sl
import signalfd.sl

[* | err:Err] -> [*]
word must if "an error" puts 1 exit end end

[* | path:str] -> [*]
word mode-put
    let p:str in 144 alloc let st in p "\0" str_cat drop st syscall.stat drop st 24 + u32@ 511 band puti cr st 144 free end end
end

# In a process of its own, whose descriptors 0 to 2 are closed: what two
# commands write and read, told in a file.
[* | out:str] -> [*]
word without-std
    let out:str in
        0 as Fd close ignore 1 as Fd close ignore 2 as Fd close ignore
        "echo" cmd_new "said" cmd_arg cmd_output let said:str code in
            "cat" cmd_new "given" cmd_stdin cmd_output let given:str code2 in
                "sh" cmd_new "-c" cmd_arg "echo o; echo e >&2" cmd_arg cmd_capture let o:str e:str code3 in
                    out said given str_cat " " str_cat o str_cat e str_cat file_write ignore
                end
            end
        end
    end
    0 exit
end

word main
    "fs-kept-" mkdtemp must let d:str in
        d "file" path_join let f:str in
            f "one" file_write must
            f 0o640 chmod must
            f "two" file_write_atomic must
            f mode-put f file_read ignore puts
            # a file copied onto itself is still there
            f f copy_file ignore f file_read ignore puts
            f tb_open must let tb in
                tb 0 0 "three " tb_replace
                tb tb_save must
                tb tb_free
            end
            f mode-put f file_read ignore puts
            # a new one is its owner's
            d "new" path_join let n:str in n "x" file_write_atomic must n mode-put end
        end
        d "out" path_join let out:str in
            fork ignore let pid in
                pid as int 0 == if out without-std end
                pid wait_code puti cr
            end
            out file_read ignore write_buf
        end
        d rm_tree ignore
        # no descriptor is left: the signal is not blocked for nothing
        16 alloc let lim in
            lim 3 ! lim 8 + 3 !
            7 lim syscall.setrlimit puti cr
            SIGUSR1 signalfd_new let fd err in err as int puti cr end
            SIGUSR1 sig_blocked? puti cr
            lim 16 free
        end
    end
    0
end
