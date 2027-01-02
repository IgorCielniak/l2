# Strings and comments that are not closed, with 0 to 80 bytes in them, at the end of a page: nothing
# behind the text is read, and the HTML is the same as with other memory after the text.

import stdlib.sl
import str.sl
import hma.sl
import web/highlight.sl

global edge             # the first byte of a page that cannot be read

# The text's copy that ends where the page does.
[* | s:str] -> [* | copy:str]
word at-edge
    let s:str in
        edge @ s.len - let p in
            p s memcpy 2drop
            p s.len
        end
    end
end

[*, language:str, start:str | n:int] -> [* | same:bool]
word same?
    let language:str start:str n in
        "a" n str_repeat let fill:str in
            start fill str_cat let code:str in
                code language highlight_html code at-edge language highlight_html
                let here:str there:str in
                    here there streq
                    here str_free there str_free
                end
                code str_free
            end
            fill str_free
        end
    end
end

[*, language:str | start:str] -> [*]
word tried
    let language:str start:str in
        0
        81 for n in language start n same? if 1 + end end
        language write_buf ": " write_buf puti cr
    end
end

[*] -> [* | int]
word main
    edge 8192 alloc 4096 + !
    edge @ 4096 0 syscall.mprotect drop
    "c" "/* " tried
    "c" "\"" tried
    "c" "'" tried
    "python" "\"\"\"" tried
    "python" "'" tried
    "javascript" "`" tried
    "rust" "/* /* " tried
    "haskell" "{- " tried
    "html" "<!-- " tried
    "lua" "--[[ " tried
    edge @ 4096 3 syscall.mprotect drop
    edge @ 4096 - 8192 free
    0
end
