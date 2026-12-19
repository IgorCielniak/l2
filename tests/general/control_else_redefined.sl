# control.sl makes else a control word its definition handles: a later
# definition of else is that word's handler too (the override is the
# name's, as l2c's), not the compiler's own else (which l2s ran, and
# which cannot close control.sl's if frame).
import stdlib.sl
import control.sl

#else [*] -> [*]
# control.sl's else, counting the else branches it opens.
word else
	ct-control-pop >r
	r@ "end" ct-control-get? dup nil? if-base
		drop "if_end" ct-label-new
	end
	dup "jump" swap ct-op-emit
	r@ "false" ct-control-get? "label" swap ct-op-emit
	"else" ct-control-frame-new
	swap "end" swap ct-control-set
	dup "end" ct-control-get? "label" swap ct-control-add-close-op
	ct-control-push
	r> drop
end
immediate
compile-only

word main
    1 if 10 else 20 end puti cr
    0 if 10 else 20 end puti cr
    0
end
