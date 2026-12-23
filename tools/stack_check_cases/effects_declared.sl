import stdlib/stdlib.sl
import libs/fn.sl
use-fn-dsl

fn add(int a, int b){
    return a+b;
}

word two 1 2 end
stack-effect two 0 1

word wrong 1 end
word set-wrong "wrong" 2 1 ct-definition-set-effect drop end compile-only
compile-time set-wrong

word main 1 add puti cr two drop 0 end
