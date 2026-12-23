# Optional control-structure overrides for L2 parser defaults.
# Import this file when you want custom compile-time implementations of
# if/else/for/while/do instead of the compiler's built-in ones.

#ct-if-open [*] -> [*]
# Compile time: opens an if frame (a branch on zero to a new label).
word ct-if-open
	"if_false" ct-label-new
	dup "branch_zero" swap ct-op-emit
	"if" ct-control-frame-new
	swap "false" swap ct-control-set
	nil "end" swap ct-control-set
	dup "false" ct-control-get? "label" swap ct-control-add-close-op
	ct-control-push
end
compile-only

#ct-if-open-with-end [* | end_label] -> [*]
# Compile time: opens an if frame whose end is end_label (an else-if chain's).
word ct-if-open-with-end
	"if_false" ct-label-new
	dup "branch_zero" swap ct-op-emit
	"if" ct-control-frame-new
	swap "false" swap ct-control-set
	swap "end" swap ct-control-set
	dup "false" ct-control-get? "label" swap ct-control-add-close-op
	dup "end" ct-control-get? "label" swap ct-control-add-close-op
	ct-control-push
end
compile-only

#if-base [*] -> [*]
# Compile time: `if` without the else-if chain handling.
word if-base ct-if-open end
immediate
compile-only

#ct-chain-if? [* | frame] -> [*, frame | flag]
# Compile time: whether an `if` continues the frame's chain: it is an
# elif's, or an else's on the if's line.
word ct-chain-if?
	dup "type" ct-control-get? "elif" string-equal? if-base 1 exit end
	dup "type" ct-control-get? "else" string-equal? if-base
		dup "line" ct-control-get? ct-parser-last-line == exit
	end
	0
end
compile-only

#if [*] -> [*]
# Compile time: `if`, also continuing an else-if chain (after `elif`, or
# `else ... if` on one line).
word if
	ct-control-depth 0 > if-base
		ct-control-peek
		ct-chain-if? if-base
			drop
			ct-control-pop >r
			r@ "end" ct-control-get? dup nil? if-base
				drop "if_end" ct-label-new
			end
			ct-if-open-with-end
			r> drop
			exit
		end
		drop
	end
	ct-if-open
end
immediate
compile-only

#ct-else-frame [* | type] -> [*]
# Compile time: the if frame's taken branch jumps to its end, and a frame
# of TYPE ("else" or "elif") holds the branch after it.
word ct-else-frame
	ct-control-pop >r
	r@ "end" ct-control-get? dup nil? if-base
		drop "if_end" ct-label-new
	end
	dup "jump" swap ct-op-emit
	r@ "false" ct-control-get? "label" swap ct-op-emit
	r> drop
	swap ct-control-frame-new
	swap "end" swap ct-control-set
	dup "end" ct-control-get? "label" swap ct-control-add-close-op
	ct-control-push
end
compile-only

#else [*] -> [*]
# Compile time: `else`: the if frame's taken branch jumps to its end.
word else "else" ct-else-frame end
immediate
compile-only

#elif [*] -> [*]
# Compile time: `elif`: as `else`, and the next `if` continues the chain,
# which one `end` closes.
word elif "elif" ct-else-frame end
immediate
compile-only

#for [*] -> [*]
# Compile time: `for`: a counted loop over the count on top.
word for
	"for_loop" ct-label-new
	"for_end" ct-label-new
	map-new
	"loop" 3 pick map-set
	"end" 2 pick map-set
	"for_begin" swap ct-op-emit
	"for" ct-control-frame-new
	swap "end" swap ct-control-set
	swap "loop" swap ct-control-set
	dup "end" ct-control-get? >r
	dup "loop" ct-control-get? >r
	map-new
	"loop" r> map-set
	"end" r> map-set
	"for_end" swap ct-control-add-close-op
	ct-control-push
end
immediate
compile-only

#while [*] -> [*]
# Compile time: `while`: opens the loop's test, until `do`.
word while
	"begin" ct-label-new
	"end" ct-label-new
	over "label" swap ct-op-emit
	"while_open" ct-control-frame-new
	swap "end" swap ct-control-set
	swap "begin" swap ct-control-set
	ct-control-push
end
immediate
compile-only

#do [*] -> [*]
# Compile time: `do`: the loop runs while the test left a nonzero value.
word do
	ct-control-pop >r
	r@ "end" ct-control-get? "branch_zero" swap ct-op-emit
	"while" ct-control-frame-new
	r@ "begin" ct-control-get? "begin" swap ct-control-set
	r@ "end" ct-control-get? "end" swap ct-control-set
	dup "begin" ct-control-get? "jump" swap ct-control-add-close-op
	dup "end" ct-control-get? "label" swap ct-control-add-close-op
	r> drop
	ct-control-push
end
immediate
compile-only

#block-opener [*] -> [*]
# Compile time: makes the next word open a block that `end` closes.
word block-opener
	ct-parser-consume token-lexeme ct-parser-register-block-opener
end
immediate
compile-only

#control-override [*] -> [*]
# Compile time: makes the next word a control word the parser hands to its definition.
word control-override
	ct-parser-consume token-lexeme ct-control-register-override
end
immediate
compile-only

block-opener if
block-opener for
block-opener while

control-override if
control-override else
control-override elif
control-override for
control-override while
control-override do
