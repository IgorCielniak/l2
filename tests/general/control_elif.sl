# control.sl's elif: a chain one end closes, a block in a condition, and an
# if after an else nested with its own end.
import stdlib/stdlib.sl
import stdlib/control.sl

word f
    dup 0 < if drop 1
    elif dup 0 == if drop 2
    elif 0 3 for 1 + end 3 == if drop 3
    else drop 4
    end
end

word g
    0 if 10
    else 1 if 20 else 30 end
    end
end

word main
    -1 f puti 0 f puti 5 f puti g puti cr
    0
end
