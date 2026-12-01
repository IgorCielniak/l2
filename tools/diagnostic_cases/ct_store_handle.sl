import stdlib.sl
import ct_store.sl
import meta.sl
word w "r" "aa" "bb" meta-reader-replace-word "k" swap ct-store-set end
compile-time w
word main 0 end
