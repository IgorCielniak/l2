import ../stdlib/stdlib.sl
import ../stdlib/io.sl
import ../stdlib/fs.sl
import ../stdlib/fmt.sl

# The file names include the process id, so concurrent runs do not collide.
word main
    syscall.getpid "/tmp/l2_write_file_test_%d.txt" sprintf
    syscall.getpid "/tmp/l2_write_file_test_%d.txt" sprintf
    with path path_len path2 path2_len in
        path @ path_len @ "hello from file_write test\n" file_write
        path @ syscall.unlink drop
        dup 0 > if
            "file_write bytes:" puts
            puti cr
            path2 @ path2_len @ "hello from file_write test\n" file_write
            path2 @ syscall.unlink drop
            dup 0 > if
                "file_write bytes:" puts
                puti cr
                path @ path_len @ str_free
                path2 @ path2_len @ str_free
                0 exit
            end
            "file_write failed errno=" puts
            puti cr
            1 exit
        end
        "file_write failed errno=" puts
        puti cr
        1
    end
end
