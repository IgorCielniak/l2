# As ct_uncaught_throw.sl, an error code from an immediate word's generator.
import stdlib.sl
import except.sl
import gen.sl

word reading try 1 gen_yield finally end -2 throw end
compile-only

word use &reading gen_new dup gen_next 2drop gen_next 2drop end
immediate compile-only

word main
    use
    0
end
