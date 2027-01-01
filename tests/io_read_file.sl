import ../stdlib/stdlib.sl
import core/io.sl
import ../stdlib/fs.sl
import ../stdlib/fmt.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

# The file name includes the process id, so concurrent runs do not collide.
word main
    syscall.getpid "/tmp/l2_read_file_test_%d.txt" sprintf let path path_len in
        path path_len "file_read_into works\n" file_write ignore

        path path_len file_size either
        dup 0 < if
            "file_size failed: " puts
            puti
            1 exit
        end
        let size in
            size alloc let buffer in
                path path_len buffer size file_read_into either
                dup 0 < if
                    "file_read_into failed: " puts
                    puti
                    1 exit
                end
                buffer swap write_buf

                path path_len buffer size file_read_into either
                dup 0 < if
                    "file_read_into failed: " puts
                    puti
                    1 exit
                end
                buffer swap write_buf

                "/tmp/l2_missing_io_file_test.txt" let missing missing_len in
                    missing missing_len file_size either
                    dup 0 < if
                        drop
                    else
                        drop 1 exit
                    end
                    missing missing_len buffer size file_read_into either
                    dup 0 < if
                        drop
                    else
                        drop 1 exit
                    end
                    missing missing_len buffer size file_read_into either
                    dup 0 < if
                        drop
                    else
                        drop 1 exit
                    end
                end

                path syscall.unlink drop
                buffer size free
                path path_len str_free
                0 exit
            end
        end
    end
end
