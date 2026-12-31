# tools/shared/firstdiff.sl - the first line in which two texts differ, as one line of text.

import stdlib.sl
import str.sl
import strbuf.sl

# "line 3: expected ..., got ...", a new text.  Two that have the same lines
# differ in the newline at their end.
[*, want:str | out:str] -> [* | own text:str]
word first_difference
    lines let out in
        lines let want in
            64 strbuf_new let sb in
                want strlist_len out strlist_len max for i in
                    i want strlist_len < if want i strlist_get else "(no more lines)" end
                    i out strlist_len < if out i strlist_get else "(no more lines)" end
                    let w:str o:str in
                        w o streq not if
                            sb "line " strbuf_append i 1 + strbuf_append_int ": expected " strbuf_append w strbuf_append
                            ", got " strbuf_append o strbuf_append drop
                            break
                        end
                    end
                end
                want strlist_free out strlist_free
                sb strbuf_len 0 == if sb "only one of them ends with a newline" strbuf_append drop end
                sb strbuf_detach
            end
        end
    end
end
