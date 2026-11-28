import ../stdlib/stdlib.sl
import ../stdlib/io.sl

# The file names include the process id, so concurrent runs do not collide.
word main
    syscall.getpid "/tmp/l2_write_file_test_%.txt" format1i
    syscall.getpid "/tmp/l2_write_file2_test_%.txt" format1i
    with path path_len path2 path2_len in
        path @ path_len @ "hello from write_file test\n" write_file
        path @ syscall.unlink drop
        dup 0 > if
            "write_file bytes:" puts
            puti cr
            path2 @ path2_len @ "hello from write_file test\n" write_file2
            path2 @ syscall.unlink drop
            dup 0 > if
                "write_file2 bytes:" puts
                puti cr
                path @ path_len @ free
                path2 @ path2_len @ free
                0 exit
            end
            "write_file2 failed errno=" puts
            puti cr
            1 exit
        end
        "write_file failed errno=" puts
        puti cr
        1
    end
end
