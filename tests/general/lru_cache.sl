# lru.sl: what was not used for the longest time goes, and each value goes once.
import stdlib.sl
import lru.sl
import str.sl
import lang/gvars.sl

global gone                     # the sum of the values that went

[* | c:Lru(int)] -> [*]
word show
    let c in
        c foreach let key:str value:int in key write_buf "=" write_buf value int>str write_buf " " write_buf end end
        "used " write_buf c lru_used int>str write_buf
        ", gone " write_buf gone @ puti cr
    end
end

[*, c:Lru(int) | key:str] -> [*]
word ask lru_find if puti cr else drop "none" puts end end

word main
    10 q( gone @ + gone! ) lru_new let c in
        c "a" 1 4 lru_put "b" 2 4 lru_put "c" 3 2 lru_put drop
        c show
        # (a is used: b is the oldest now)
        c "a" ask
        c "d" 4 1 lru_put drop
        c show
        c "b" ask
        # (another value for a key, larger)
        c "a" 10 7 lru_put drop
        c show
        # (too large to be kept: what the key had goes as well)
        c "a" 20 11 lru_put drop
        c show
        c "d" lru_contains? puti c "a" lru_contains? puti cr
        c "d" lru_remove puti "d" lru_remove puti drop cr
        c show
        c "" 5 0 lru_put drop
        c "" ask
        c foreach let key:str value in c key lru_remove 2drop end end
        c show
        c lru_hits swap puti " " write_buf puti cr
        # (many: the last 10 stay)
        1000 for i in c i int>str i 1 lru_put drop end
        c lru_len puti cr
        c show
        c lru_free
    end
    gone @ puti cr
    # (each once: 1 to 5, 10, 20 and 0 to 999)
    gone @ 15 30 + 499500 + == puti cr
    0
end
