extern eval_program 2 1

import stdlib.sl

# libs/fn.sl through eval_program (main.c's compiler): functions with
# `return`, `let`, assignment and no return, the call syntax `f(x)`, which a
# language pack's token hook rewrites, and the DSL mode (use-fn-dsl: grammar
# rewrites owned by its pack).  Each prints 1 for success.
word main
    "import stdlib.sl import libs/fn.sl
fn add(int a, int b) { return a + b; }
fn scale(int x) { let number y = x * 3; y = y - 1; return y; }
fn show(int x) { x puti cr }
word main 2 3 add puti cr 5 scale puti cr 7 show end" eval_program 0 == puti cr
    "import stdlib.sl import libs/fn.sl
fn twice(number v) { return v + v; }
word main twice(21) puti cr end" eval_program 0 == puti cr
    "import stdlib.sl import libs/fn.sl use-fn-dsl
fun inc1(number x) { x 1 + }
word main 41 inc1 puti cr end" eval_program 0 == puti cr
    0
end
