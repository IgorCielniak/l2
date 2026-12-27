import stdlib.sl

# --check-rstack with R: effects: a word whose comment says it leaves cells
# on its caller's return stack, or takes them, or reads them, passes the
# check at its returns, and its callers are followed with that effect; the
# same for one declared in cells (rstack-effect), also after its code, and
# for compile-time words.

[*] -> [* | n:int]  R: [* | n:int] -> [* | n:int]
word i r@ end

[* | n:int] -> [*]  R: [*] -> [*, saved:any | n:int]
word frame 7 >r >r end

[*] -> [*, a:any | b:any]  R: [*, a:any | b:any] -> [*]
word unframe r> r> swap end

[*] -> [*]  R: [*, a | b] -> [*, b | a]
word caller-swap rswap end

word gpush >r end
rstack-effect gpush 0 1
word gpop r> end
rstack-effect gpop 1 0

[*] -> [*]  R: [*] -> [*, a:any | b:any]
word ct-frame 3 >r 4 >r end
compile-only
word ct-unframe r> r> + end
compile-only
rstack-effect ct-unframe 2 0
word ct-sum ct-frame ct-unframe end
compile-only
# (the sum, 7, put in the program's code)
word seven list-new 0 ct-parser-peek ct-sum int>string token-with-lexeme list-append ct-parser-inject end
immediate

word main
    3 for i puti end cr
    5 frame unframe puti puti cr
    1 >r 2 >r caller-swap r> r> puti puti cr
    6 gpush gpop puti cr
    seven puti cr
    0
end
