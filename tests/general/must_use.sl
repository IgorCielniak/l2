import stdlib.sl

# must-use: a drop or 2drop right after the call warns (-W must-use, the
# .meta.json's), ignore does not; a word of your own, an :asm word and one
# marked through the modifier API.

#status [*] -> [* | code]
word status 0 end
must-use

#two [*] -> [*, a | b]
:asm two {
    sub r12, 16
    mov qword [r12 + 8], 1
    mov qword [r12], 2
}
;
must-use

#late [*] -> [* | n]
word late 5 end

word mark "late" ct-definition-get-by-name drop "handle" map-get drop "must-use" 1 ct-def-set-flag end
compile-only
compile-time mark

word main
    status drop
    status ignore
    two 2drop
    two ignore drop
    late drop
    open_pipe close drop close ignore
    status puti cr
    0
end
