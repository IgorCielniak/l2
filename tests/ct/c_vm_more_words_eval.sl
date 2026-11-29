extern eval_program 2 1

import stdlib.sl

# Each eval_program body runs its `main` in main.c's compile-time VM; the
# results match the Python compile-time VM's for the same code.
word main
   "import stdlib.sl word main list-new 1 list-append \"a\" list-append list-new 2 list-append list-append dup list-new 2 list-append list-contains? puti cr \"a\" list-contains? puti cr end" eval_program drop
   "import stdlib.sl word main list-new 5 list-append 6 list-append 7 list-append dup 7 list-find puti cr puti cr 9 list-find puti cr puti cr end" eval_program drop
   "import stdlib.sl word main list-new 1 list-append 3 list-append 1 2 list-insert 3 4 list-insert -1 0 list-insert repr puts cr end" eval_program drop
   "import stdlib.sl word main list-new 1 list-append 2 list-append 3 list-append -1 list-remove puti cr 0 list-remove puti cr repr puts cr end" eval_program drop
   "import stdlib.sl word main list-new 1 list-append 2 list-append 3 list-append 4 list-append dup 1 -1 list-slice repr puts cr dup -10 2 list-slice repr puts cr 3 1 list-slice repr puts cr end" eval_program drop
   "import stdlib.sl word main list-new list-new 1 list-append list-append dup list-deep-clone dup 0 list-get 9 list-append drop repr puts cr repr puts cr end" eval_program drop
   "import stdlib.sl word main map-new \"a\" 1 map-set dup map-clone \"b\" 2 map-set map-length puti cr map-length puti cr end" eval_program drop
   "import stdlib.sl word main map-new \"a\" 1 map-set \"b\" 2 map-set \"c\" 3 map-set \"b\" map-delete puti cr \"zz\" map-delete puti cr map-keys repr puts cr end" eval_program drop
   "import stdlib.sl word main map-new \"a\" 1 map-set \"b\" 2 map-set map-new \"b\" 9 map-set \"c\" 3 map-set map-merge repr puts cr end" eval_program drop
   "import stdlib.sl word main list-new \"x\" list-append \"y\" list-append \"z\" list-append \", \" string-join puts cr end" eval_program drop
   "import stdlib.sl word main \"a,b,,c\" \",\" string-split repr puts cr \"abc\" \",\" string-split list-length puti cr end" eval_program drop
   "import stdlib.sl word main \"  hi there \\t\\n\" string-strip repr puts cr \"MiXeD Größe\" dup string-lower puts cr string-upper puts cr end" eval_program drop
   "import stdlib.sl word main \"größe\" string-utf8-length puti cr \"\" string-utf8-length puti cr end" eval_program drop
   "import stdlib.sl word main map-new \"k\" list-new 1 list-append nil list-append \"q\\\"\\n\" list-append map-set 2 \"two\" map-set nil 5 map-set \"é😀\" 1 map-set repr puts cr end" eval_program drop
   "import stdlib.sl word main 1 static-assert 5 static-assert \"ok\" puts cr end" eval_program drop
   "import stdlib.sl word main \"zz\" token? puti cr 1 token? puti cr end" eval_program drop
   "import stdlib.sl word main \"list-new\" ct-definition-exists? puti cr \"no-such-word-xyz\" ct-definition-exists? puti cr end" eval_program drop
   "import stdlib.sl word main \"string-sp\" ct-definition-list-names-prefix repr puts cr ct-definition-list-names list-length 100 > puti cr end" eval_program drop
   # errors make eval_program fail (prints 0: the result is not success)
   "import stdlib.sl word main 0 static-assert end" eval_program 0 == puti cr
   "import stdlib.sl word main \"a\" static-assert end" eval_program 0 == puti cr
   "import stdlib.sl word main \"abc\" \"\" string-split end" eval_program 0 == puti cr
   "import stdlib.sl word main list-new 2 1 list-insert end" eval_program 0 == puti cr
   "import stdlib.sl word main list-new 1 list-append \",\" string-join end" eval_program 0 == puti cr
   "import stdlib.sl word main list-new 0 list-remove end" eval_program 0 == puti cr
   "import stdlib.sl word main \"\" ct-definition-exists? end" eval_program 0 == puti cr
   "c vm more words ok" puts cr
   0
end
