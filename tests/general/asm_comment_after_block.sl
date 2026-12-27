# An :asm body after a definition with blocks (a let around a loop, an
# if) is text: an apostrophe in its comments is no character literal for
# the scans that match blocks' ends, a preserve or priority line before it
# included.

import stdlib.sl

#walk [* | n] -> [* | sum]
word walk
    0
    let n s in
        while n 0 != do
            s n + s! n 1 - n!
        end
        s
    end
end

preserve :asm seven {
    ; it's seven
    sub r12, 8
    mov qword [r12], 7
}
;

#odd? [* | n] -> [* | flag]
word odd? 1 band if 1 else 0 end end

priority 5 :asm eight {
    ; eight's here
    sub r12, 8
    mov qword [r12], 8
}
;

word main
    4 walk puti cr
    seven eight + puti cr
    3 odd? puti cr
    0
end
