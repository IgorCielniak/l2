import stdlib.sl

# must-use: a drop or 2drop right after the call warns (by default),
# ignore does not; a word of your own, an :asm word and one
# marked through the modifier API.  So does one whose effect says that the
# result is an error, or may be one.

[*] -> [* | code:int]
word status 0 end
must-use

[*] -> [*, a:any | b:any]
:asm two {
    sub r12, 16
    mov qword [r12 + 8], 1
    mov qword [r12], 2
}
;
must-use

[*] -> [* | n:int]
word late 5 end

word mark "late" ct-def-find "must-use" 1 ct-def-set-flag end
compile-only
compile-time mark

[* | n:int] -> [* | int|Err]
word small dup 9 > if drop -22 end end

[* | n:int] -> [*, int|Err | text:int]
word small-too small 1 end

[*] -> [*, n:int | err:Err]
word gives 3 0 end

word main
    status drop
    status ignore
    two 2drop
    two ignore drop
    late drop
    open_pipe drop close drop close ignore
    gives drop puti gives 2drop gives ignore puti gives nip if 1 puti end cr
    status puti cr
    4 small drop 5 small ignore 6 small-too 2drop 7 small-too drop puti cr
    0
end
