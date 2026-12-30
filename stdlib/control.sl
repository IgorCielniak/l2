# Words of a program's own that open, go on with and close blocks, as if and while do
# (blocks.sl has the language's).
#
#   block-word unless   branch_zero body  jump over  label body   => label over ;
#
# block-word NAME [after TYPE] [as TYPE] [loop CONTINUE BREAK] [with LABEL...] [then WORD]
#     OPERATION... [=> OPERATION...] ;
#
# says what is placed where the word is and, after the =>, where its block ends
# (docs/reference/compile_time_api.md, ct-block-define).

# Compile time: the block word defined by the text after it, to its `;`.
[*] -> [*]
word block-word ct-block-define end
immediate
compile-only

# Compile time: makes the next word open a block that `end` closes.
[*] -> [*]
word block-opener
	ct-parser-consume token-lexeme ct-parser-register-block-opener
end
immediate
compile-only

# Compile time: makes the next word a control word the parser hands to its definition.
[*] -> [*]
word control-override
	ct-parser-consume token-lexeme ct-control-register-override
end
immediate
compile-only
