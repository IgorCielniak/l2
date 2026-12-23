import stdlib.sl

# ct-definition-register-source reads each definition to the end that
# closes it: an if on the line of an else continues the else's chain (one
# end closes both), and a block opener compile-time code registered opens
# a block, past the 64th too.
word blk ct-parser-consume drop end immediate compile-only

word ct-check
    "word ra dup 0 == if drop 10 else dup 1 == if drop 20 else drop 30 end end
word rb 7 end
:asm rc { sub r12, 8
 mov qword [r12], 8 } ;" ct-definition-register-source
    list-length 3 == static-assert
    "op0" ct-parser-register-block-opener
    "op1" ct-parser-register-block-opener
    "op2" ct-parser-register-block-opener
    "op3" ct-parser-register-block-opener
    "op4" ct-parser-register-block-opener
    "op5" ct-parser-register-block-opener
    "op6" ct-parser-register-block-opener
    "op7" ct-parser-register-block-opener
    "op8" ct-parser-register-block-opener
    "op9" ct-parser-register-block-opener
    "op10" ct-parser-register-block-opener
    "op11" ct-parser-register-block-opener
    "op12" ct-parser-register-block-opener
    "op13" ct-parser-register-block-opener
    "op14" ct-parser-register-block-opener
    "op15" ct-parser-register-block-opener
    "op16" ct-parser-register-block-opener
    "op17" ct-parser-register-block-opener
    "op18" ct-parser-register-block-opener
    "op19" ct-parser-register-block-opener
    "op20" ct-parser-register-block-opener
    "op21" ct-parser-register-block-opener
    "op22" ct-parser-register-block-opener
    "op23" ct-parser-register-block-opener
    "op24" ct-parser-register-block-opener
    "op25" ct-parser-register-block-opener
    "op26" ct-parser-register-block-opener
    "op27" ct-parser-register-block-opener
    "op28" ct-parser-register-block-opener
    "op29" ct-parser-register-block-opener
    "op30" ct-parser-register-block-opener
    "op31" ct-parser-register-block-opener
    "op32" ct-parser-register-block-opener
    "op33" ct-parser-register-block-opener
    "op34" ct-parser-register-block-opener
    "op35" ct-parser-register-block-opener
    "op36" ct-parser-register-block-opener
    "op37" ct-parser-register-block-opener
    "op38" ct-parser-register-block-opener
    "op39" ct-parser-register-block-opener
    "op40" ct-parser-register-block-opener
    "op41" ct-parser-register-block-opener
    "op42" ct-parser-register-block-opener
    "op43" ct-parser-register-block-opener
    "op44" ct-parser-register-block-opener
    "op45" ct-parser-register-block-opener
    "op46" ct-parser-register-block-opener
    "op47" ct-parser-register-block-opener
    "op48" ct-parser-register-block-opener
    "op49" ct-parser-register-block-opener
    "op50" ct-parser-register-block-opener
    "op51" ct-parser-register-block-opener
    "op52" ct-parser-register-block-opener
    "op53" ct-parser-register-block-opener
    "op54" ct-parser-register-block-opener
    "op55" ct-parser-register-block-opener
    "op56" ct-parser-register-block-opener
    "op57" ct-parser-register-block-opener
    "op58" ct-parser-register-block-opener
    "op59" ct-parser-register-block-opener
    "op60" ct-parser-register-block-opener
    "op61" ct-parser-register-block-opener
    "op62" ct-parser-register-block-opener
    "op63" ct-parser-register-block-opener
    "op64" ct-parser-register-block-opener
    "op65" ct-parser-register-block-opener
    "op66" ct-parser-register-block-opener
    "op67" ct-parser-register-block-opener
    "op68" ct-parser-register-block-opener
    "op69" ct-parser-register-block-opener
    "blk" ct-parser-register-block-opener
    "word rd blk end 5 end
word re 6 end" ct-definition-register-source
    list-length 2 == static-assert
end compile-only
compile-time ct-check

word main
    0 ra puti cr 1 ra puti cr 2 ra puti cr
    rb puti cr rc puti cr rd puti cr re puti cr 0
end
