# A word of the standard library renamed, and one cloned, by compile-time code,
# with a new word of the old name that calls it (in eval the library's code is
# there before the program's).
import stdlib/stdlib.sl
import stdlib/linux.sl

word wrap-them
    "close" "_old_close" ct-definition-rename-by-name static-assert
    "strlen" "_old_strlen" ct-definition-clone-by-name static-assert drop
end
compile-only
compile-time wrap-them

word close "close" puts _old_close end
priority 1
word strlen _old_strlen 100 + end

word dup_fd syscall.dup as Fd end

word main
    1 dup_fd close puti cr
    1 dup_fd _old_close puti cr
    "four\0" drop strlen puti cr
    0
end
