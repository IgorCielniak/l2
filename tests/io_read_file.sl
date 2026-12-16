import ../stdlib/stdlib.sl
import ../stdlib/io.sl
import ../stdlib/fs.sl
import ../stdlib/fmt.sl

# The file name includes the process id, so concurrent runs do not collide.
word main
    syscall.getpid "/tmp/l2_read_file_test_%d.txt" sprintf with path path_len in
        path @ path_len @ "file_read_into works\n" file_write drop

        path @ path_len @ file_size
        dup 0 < if
            "file_size failed: " puts
            puti
            1 exit
        end
        with size in
            size @ alloc with buffer in
                path @ path_len @ buffer @ size @ file_read_into
                dup 0 < if
                    "file_read_into failed: " puts
                    puti
                    1 exit
                end
                buffer @ swap write_buf

                path @ path_len @ buffer @ size @ file_read_into
                dup 0 < if
                    "file_read_into failed: " puts
                    puti
                    1 exit
                end
                buffer @ swap write_buf

                "/tmp/l2_missing_io_file_test.txt" with missing missing_len in
                    missing @ missing_len @ file_size
                    dup 0 < if
                        drop
                    else
                        drop 1 exit
                    end
                    missing @ missing_len @ buffer @ size @ file_read_into
                    dup 0 < if
                        drop
                    else
                        drop 1 exit
                    end
                    missing @ missing_len @ buffer @ size @ file_read_into
                    dup 0 < if
                        drop
                    else
                        drop 1 exit
                    end
                end

                path @ syscall.unlink drop
                buffer @ size @ free
                path @ path_len @ str_free
                0 exit
            end
        end
    end
end
