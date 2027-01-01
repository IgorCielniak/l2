# -W memory: what it says of memory used after it was freed, freed twice, freed
# on one way and not on another, lost in a loop or never freed, that it is
# silent where it is not certain, and the marks in effects.
#
#   selfhost/l2s tools/l2tests/test_memory_check.sl -o build/l2tests/test_memory_check
#   build/l2tests/test_memory_check

import ./support.sl

# What the compiler says of the words with -W OPTION: "LINE MESSAGE" each.
# (The text starts at line 2; nobody calls its words, so each may run often.)
[*, option:ptr, option_len:int, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word told
    let o on a n in
        "lib.sl" "import stdlib.sl\nimport hma.sl\nimport strbuf.sl\nimport str.sl\nimport dyn_arr.sl\n" write-scratch 2drop
        "import lib.sl\n" a n str_cat
        "\nword main end\n" str_cat let t tn in
            "memory.sl" t tn write-scratch 2drop
        end
        scratch l2s-in "memory.sl --no-cache --check -W " o on str_cat args run
    end
    256 strbuf_new err lines let sb sl in
        sl strlist_len for i in
            sl i strlist_get let a n in
                a n "[warning-memory" index_of 0 >= if
                    sl i 1 + strlist_get ':' split_char 1 strlist_get sb -rot strbuf_append drop
                    sb " " strbuf_append a n "]: " index_of 3 + let k in a k + n k - end strbuf_append "\n" strbuf_append drop
                end
            end
        end
        sb strbuf_detach
    end
end

# As told with -W memory, for a text with a main of its own.
[* | text:str] -> [*, addr:ptr | len:int]
word main-told
    let text:str in
        "main.sl" "import stdlib.sl\nimport str.sl\n" text str_cat let a n in a n write-scratch 2drop a n str_free end
    end
    scratch l2s-in "main.sl --no-cache --check -W memory" args run
    256 strbuf_new err lines let sb sl in
        sl strlist_len for i in
            sl i strlist_get let a n in
                a n "warning[warning-memory]: " starts_with? if
                    sl i 1 + strlist_get ':' split_char 1 strlist_get parse_int drop 1 - sb swap strbuf_append_int drop
                    sb " " strbuf_append a 25 + n 25 - strbuf_append "\n" strbuf_append drop
                end
            end
        end
        sb strbuf_detach
    end
end

[*, text:ptr | text_len:int] -> [*]
word silent "memory=all" 2swap told "" assert-str= code 0 assert= end

test "used after it was freed, freed twice, returned after that"
    "memory" "word f 64 halloc let p in p 7 !\n p hfree p @ puti end end" told
    "3 the memory `halloc` makes (line 2) is used after it was freed on line 3\n" assert-str=
    "memory" "word f 64 halloc let p in p hfree\n p hfree end end" told
    "3 the memory `halloc` makes (line 2) is freed twice: it was freed on line 2\n" assert-str=
    "memory" "word f \"a\" \"b\" str_cat 2dup str_free end" told
    "2 the word returns the memory `str_cat` makes after freeing it on line 2\n" assert-str=
end

test "freed with another allocator's word"
    "memory" "word f 64 halloc let p in\n p 64 free end end\nword g 64 alloc hfree \"a\" str_copy free end" told
    "3 the memory `halloc` makes (line 2) is given to another allocator: it is freed with `hfree`\n4 the memory `alloc` makes (line 4) is given to another allocator: it is freed with `free`\n4 the memory `str_copy` makes (line 4) is given to another allocator: it is freed with `hfree`\n" assert-str=
    # (through words: whose it is, and where a word gives it back to)
    "memory" "word made 40 halloc end\nword gone 40 free end\nword f made gone end" told
    "4 the memory `made` makes (line 4) is given to another allocator: it is freed with `hfree`\n" assert-str=
    "import hma.sl\nword made 40 halloc end\nword gone 40 free end\nword f made hfree 40 alloc gone \"a\" str_copy str_free 64 halloc 128 hrealloc hfree end" silent
    # (not where it may be from either, or a word frees by both)
    "word f let n in n if 64 halloc else 64 alloc end let p in n if p hfree else p 64 free end end end end" silent
end

test "what a freed value held"
    "memory" "word f 64 strbuf_new \"ab\" strbuf_append let sb in\n sb strbuf_str let a n in sb strbuf_free\n a n puts end end end" told
    "4 the result of `strbuf_str` (line 3) is used, but the memory it lives in, which `strbuf_new` makes (line 2), was freed on line 3\n" assert-str=
end

test "freed on one way, not on another"
    "memory" "word f let n in 64 halloc let p in\n n 0 < if 0 ret end\n p 7 ! p @ p hfree end end end" told
    "2 the memory `halloc` makes is freed on line 4, but not on the way that ends on line 3\n" assert-str=
end

test "lost in each round of a loop"
    "memory" "word f let n in n for i in\n i int>str \"x\" str_cat puts end end end" told
    "3 the memory `str_cat` makes in each round of the loop is never freed\n" assert-str=
end

test "a for whose rounds a literal gives, its index, a break and a return in it"
    "memory" "word f 3 for i in i puti end\n 64 halloc let p in p hfree\n p @ puti end end" told
    "4 the memory `halloc` makes (line 3) is used after it was freed on line 3\n" assert-str=
    "memory" "word f 3 for i in\n i int>str \"x\" str_cat puts end end" told
    "3 the memory `str_cat` makes in each round of the loop is never freed\n" assert-str=
    "memory" "word f let n in n for i in i 3 == if break end i 5 == if ret end end\n 64 halloc let p in p hfree\n p @ puti end end end" told
    "4 the memory `halloc` makes (line 3) is used after it was freed on line 3\n" assert-str=
end

test "in main and what it calls once: a loop of 16 rounds or more is told"
    # (the text's own main is the last: this one is called once, by it)
    "word once\n 15 for i in i int>str \"x\" str_cat puts end\n 16 for i in i int>str \"x\" str_cat puts end\n 4 for i in 4 for k in k int>str \"x\" str_cat puts end end end"
    "\nword main once argc let n in\n n for i in i int>str \"x\" str_cat puts end\n 3 for i in i int>str \"y\" str_cat puts end\n \"a\" \"b\" str_cat puts end 0 end\n" str_cat
    main-told
    # (the rounds of one loop in another count together)
    "4 the memory `str_cat` makes in each round of the loop is never freed
5 the memory `str_cat` makes in each round of the loop is never freed
7 the memory `str_cat` makes in each round of the loop is never freed
" assert-str=
end

test "made in a loop once, when it is not there yet"
    "word f 0 let n p in n for i in\n p 0 == if 64 halloc p! end p @ puti end p if p hfree end end end" silent
    "word f 0 let n p in n for i in\n i 3 > if p not if 64 halloc p! end end end p if p hfree end end end" silent
end

test "through a match, a printf and a list"
    "memory" "word f let k p in k match [1] => 1 [2] => k match [3] => 4 [_] => 5 end [_] => 2 end puti\n 64 halloc let q in q hfree\n q @ puti end end end" told
    "4 the memory `halloc` makes (line 3) is used after it was freed on line 3\n" assert-str=
    "memory" "word f let k in k match\n [1] => 64 halloc let q in q hfree\n q @ puti end\n [2] => 3 puti end end end\nword g let k in k f 64 halloc let p in p hfree p\n @ puti end end end" told
    "4 the memory `halloc` makes (line 3) is used after it was freed on line 3\n7 the memory `halloc` makes (line 6) is used after it was freed on line 6\n" assert-str=
    "memory" "import fmt.sl\nword f let n in n for i in\n i \"%d\" sprintf \"%s\" printf end end end" told
    "4 the memory `sprintf` makes in each round of the loop is never freed\n" assert-str=
    "memory" "import fmt.sl\nword f \"a\" \"b\" str_cat let a n in a n str_free\n a n \"%s\" printf end end" told
    "4 the memory `str_cat` makes (line 3) is used after it was freed on line 3\n" assert-str=
    "memory" "word f [ 1 2 3 ] drop 64 halloc let q in q hfree\n q @ puti end end" told
    "3 the memory `halloc` makes (line 2) is used after it was freed on line 2\n" assert-str=
    # (which clause says that there is none is not known)
    "import fmt.sl\nword f let n in 64 strbuf_new n \"%d\" strbuf_printf let sb in sb strbuf_str puts sb strbuf_free end end end" silent
    "word f 8 try_halloc let p ok in ok match [0] => [_] => p hfree end end end" silent
end

test "never freed: only with memory=all"
    "word f 64 halloc let p in p 7 ! p @ puti end end\nword g \"a\" \"b\" str_cat let a n in \"c\" \"d\" str_cat n! a! a n puts a n str_free end end"
    2dup "memory" 2swap told "" assert-str=
    "memory=all" 2swap told
    "2 the memory `halloc` makes is never freed\n3 the memory `str_cat` makes is never freed\n" assert-str=
end

test "through the words called"
    # (what makes memory, what frees it and what keeps it, by their code)
    "memory=all" "word made int>str \"#\" str_cat end\nword gone hfree end\nglobal g\nword kept g! end\nword a 3 made puts end\nword b 8 halloc dup gone gone end\nword c 8 halloc kept end" told
    "6 the memory `made` makes is never freed\n7 the memory `halloc` makes (line 7) is freed twice: it was freed on line 7\n" assert-str=
end

test "a string appended to a buffer is not kept by it"
    "memory=all" "import strbuf.sl\n[*, n:int | sb:ptr] -> [*]\nword a let n sb:ptr in sb n int>str \"#\" str_cat strbuf_append drop end end" told
    "4 the memory `str_cat` makes is never freed\n" assert-str=
end

test "own in a comment says it where the code does not"
    "memory=all" "[*] -> [* | own p:ptr]\n:asm mk { sub r12, 8\n mov qword [r12], 0 } ;\n[* | own p:ptr] -> [*]\n:asm eat { add r12, 8 } ;\nword a mk eat end\nword b mk drop end" told
    "8 the memory `mk` makes is never freed\n" assert-str=
    # (with an error, or as one: only when it is none)
    "memory=all" "[*] -> [*, own p:ptr | e:Err]\n:asm mk { sub r12, 16\n mov qword [r12], 0\n mov qword [r12 + 8], 0 } ;\n[*] -> [* | own p:ptr]\n:asm one { sub r12, 8\n mov qword [r12], 0 } ;\nword a mk 0 < if drop ret end hfree end\nword b one dup as int 0 < if drop ret end hfree end\nword c one dup as int 0 < if drop ret end drop end" told
    "11 the memory `one` makes is never freed\n" assert-str=
    # (with a flag: only when it says so)
    "memory=all" "[*] -> [*, own p:ptr | ok:bool]\n:asm mk { sub r12, 16\n mov qword [r12], 0\n mov qword [r12 + 8], 0 } ;\nword a mk not if drop ret end hfree end" told "" assert-str=
end

test "new memory, or none and an error"
    # (the code says it: 0 and an error on one way, memory and 0 on the other)
    "memory=all" "word mk let n in n 0 < if 0 as ptr -2 ret end n halloc 0 end end\nword a 8 mk 0 != if drop ret end hfree end\nword b 8 mk 0 < if drop ret end hfree end\nword c 8 mk if drop ret end drop end" told
    "5 the memory `mk` makes is never freed\n" assert-str=
    # (the ways come together before the return: which it was is not known)
    "word mk let n in 8 halloc let p in n dup 0 < if p hfree 0 as ptr swap else drop p 0 end end end end\nword a 8 mk 0 != if drop ret end hfree end" silent
end

test "a word's own buffer is freed, or a literal"
    # (int>str: `tmp` in its effect; the crash comes far away from there)
    "memory" "word f let k in\n k int>str let a n in a n puts\n a n str_free end end end" told
    "4 the result of `int>str` (line 3) is freed: it is the word's own buffer, which a later call overwrites\n" assert-str=
    "memory" "word f \"ab\" let a n in\n n if a hfree end end end" told
    "3 a string literal (line 2) is freed: it is a part of the program\n" assert-str=
    # (also through a word that gives it back)
    "memory" "word name int>str end\nword f 3 name str_free end" told
    "3 the result of `name` (line 3) is freed: it is the word's own buffer, which a later call overwrites\n" assert-str=
    "memory" "word f \"ab\" let a n in a n puts\n a hfree end end" told
    "3 a string literal (line 2) is freed: it is a part of the program\n" assert-str=
    "word f 5 int>str str_copy str_free end" silent
    "word f \"\" let s:str in 3 for s.len if s str_free end \"a\" \"b\" str_cat s! end s str_free end end" silent
    "word f let k in k if \"a\" \"b\" str_cat else k int>str end let a n in a n puts k if a n str_free end end end end" silent
    "word f let k in 0 0 let a n in k if \"a\" \"b\" str_cat n! a! end a if a n str_free end end end end" silent
end

test "own and tmp in an effect above the word"
    "memory=all" "[*] -> [* | own p:ptr:rax]\n:asm mk { xor eax, eax } ;\n[* | own ptr:rax] -> [*]\n:asm eat { } ;\nword a mk eat end\nword b mk drop end" told
    "7 the memory `mk` makes is never freed\n" assert-str=
    # (an own output of the type of an own input is that memory again)
    "memory=all" "[*, own ptr | int] -> [* | own ptr]\n:asm more { add r12, 8 } ;\nword a 8 halloc 1 more drop end\nword b 8 halloc let p in p 1 more p! p hfree end end" told
    "4 the memory `halloc` makes is never freed\n" assert-str=
    # (not when they have two names: it is another one)
    "memory=all" "[* | own sb:ptr] -> [* | own text:ptr]\n:asm out { } ;\nword a 8 halloc out drop end" told
    "4 the memory `out` makes is never freed\n" assert-str=
    "memory" "[*] -> [* | tmp p:ptr:rax]\n:asm buf { xor eax, eax } ;\nword a buf hfree end" told
    "4 the result of `buf` (line 4) is freed: it is the word's own buffer, which a later call overwrites\n" assert-str=
end

test "a result that lives in another's memory: `text:ptr in sb`"
    # (used after it was freed, by the library's word or one that gives it on)
    "memory" "word f 16 strbuf_new let sb in sb strbuf_str let t n in\n sb strbuf_free\n t n puts end end end" told
    "4 the result of `strbuf_str` (line 2) is used, but the memory it lives in, which `strbuf_new` makes (line 2), was freed on line 3\n" assert-str=
    "memory" "word g strbuf_str end\nword f 16 strbuf_new let sb in sb g let t n in\n sb strbuf_free\n t n puts end end end" told
    "5 the result of `g` (line 3) is used, but the memory it lives in, which `strbuf_new` makes (line 3), was freed on line 4\n" assert-str=
    # (returned, and freed by a defer)
    "memory" "word f 16 strbuf_new let sb in defer sb strbuf_free end\n sb strbuf_str end end" told
    "3 the word returns the result of `strbuf_str` (line 3), but the memory it lives in, which `strbuf_new` makes (line 2), was freed on line 2\n" assert-str=
    # (one in one in it; an input's)
    "memory" "[* | own p:ptr] -> [*]\nword done hfree end\n[* | p:ptr] -> [* | q:ptr in p]\nword part 8 + @ as ptr end\nword f 8 halloc let p in p part part let q in\n p done\n q @ puti end end end" told
    "8 the result of `part` (line 6) is used, but the memory it lives in, which `halloc` makes (line 6), was freed on line 7\n" assert-str=
    # (freed on its own)
    "memory" "word f 16 strbuf_new let sb in\n sb strbuf_str str_free\n sb strbuf_free end end" told
    "3 the result of `strbuf_str` (line 3) is freed on its own: it lives in the memory `strbuf_new` makes (line 2)\n" assert-str=
    # (also when the whole is the caller's)
    "memory" "word f let sb in\n sb strbuf_str str_free end end" told
    "3 the result of `strbuf_str` (line 3) is freed on its own: it lives in other memory\n" assert-str=
    "word f let sb in\n sb strbuf_data hfree sb hfree end end" silent
    "word f 16 strbuf_new let sb in sb strbuf_str puts sb strbuf_free end end" silent
    "word f 3 for 16 strbuf_new let sb in sb strbuf_str let t n in t n puts sb strbuf_free end end end end" silent
    "word f let k in 16 strbuf_new let sb in sb strbuf_str let t n in k if sb strbuf_free else t n puts sb strbuf_free end end end end end" silent
    # (what was in it is the text that strbuf_detach leaves)
    "word f 16 strbuf_new let sb in sb strbuf_str drop let t in sb strbuf_detach t u8@ puti str_free end end end" silent
    "word f 16 strbuf_new let sb in \"\" let t n in 3 for i in sb strbuf_str n! t! end t n puts sb strbuf_free end end end" silent
end

test "`in` names an input, at what a word leaves"
    "in.sl" "import stdlib.sl\n[* | sb:ptr] -> [* | t:ptr in sc]\nword a end\n[* | sb:ptr in x] -> [*]\nword b drop end\n[* | p:ptr] -> [* | x:ptr in]\nword c end\nword main 0 end\n" write-scratch 2drop
    scratch l2s-in "in.sl --check --no-cache" args run
    err "`in sc`: no input has that name" assert-contains
    err "`in` stands at what a word leaves, and names an input" assert-contains
    err "`in` is followed by the name of an input: `text:ptr in buffer`" assert-contains
end

test "a list a word gives back"
    # (own arr -> own arr of one name: the memory that went in, maybe moved)
    "memory=all" "word f 8 da_new 1 da_push da_len puti end\nword g 8 da_new let l in l 1 da_push l! l da_free l da_len puti end end" told
    "2 the memory `da_new` makes is never freed\n3 the memory `da_new` makes (line 3) is used after it was freed on line 3\n" assert-str=
    "word f 8 da_new let l in l 1 da_push drop l da_free end end" silent
    "word f 8 da_new let l in 3 for i in l i da_push l! end l da_free end end" silent
end

test "silent where it is right"
    "word f let k in 0 let p in k if 64 halloc p! end k if p @ puti end p if p hfree end end end end" silent
    "word f 64 halloc let p in defer p hfree end p 5 ! p @ puti end end" silent
    "global g_x word f 64 halloc g_x! end" silent
    "word f 8 da_new let l in l \"a\" \"b\" str_cat drop da_push l! l end end" silent
    "word f let n in 0 0 let a k in n for i in k if a k str_free end i int>str \"x\" str_cat k! a! end k if a k str_free end end end end" silent
    "word f 16 strbuf_new \"x\" strbuf_append strbuf_detach 2dup puts str_free end" silent
    "word f 64 halloc dup 0 == if drop ret end hfree end" silent
    "word f begin 64 halloc let p in p @ 3 == if p hfree break end p hfree end again end" silent
    "word f let k in \"a\" \"b\" str_cat let a n in k if a n puts a n str_free else a n eputs a n str_free end end end end" silent
    "word f \"a\" \"b\" str_cat end" silent
end

test "a cell left behind is no use of it"
    # (a quotation takes nothing from the stack; main returns to nobody)
    "word f \"x\" str_copy 2dup str_free 5 q( puti ) swap drop drop 2drop end" silent
    "memory3.sl" "import hma.sl\nword main 64 halloc dup hfree end\n" write-scratch 2drop
    scratch l2s-in "memory3.sl --no-cache --check -W memory" args run err "" assert-str=
end

test "a local's address"
    # (a word given it may put other memory there)
    "word fill let p in p 8 halloc ! end end\nword f 8 halloc let x in x hfree &x fill x hfree end end" silent
    "word f 8 halloc 0 let x y in &y x ! y hfree end end" silent
    "word f 8 halloc let x in &x @ hfree end end" silent
    "memory" "word f 8 halloc let x in &x drop x hfree\n x hfree end end" told
    "3 the memory `halloc` makes (line 2) is freed twice: it was freed on line 2\n" assert-str=
end

test "silent where it is not certain"
    # (freed under a condition and then used; in each round of a loop)
    "word f let k in 64 halloc let p in k if p hfree end p 1 ! end end end" silent
    "word f 64 halloc let p in 3 for i in p @ puti p hfree end end end" silent
end

test "a word main calls once keeps what it likes; what is certain is told without the option"
    "memory2.sl" "import hma.sl\nword f 64 halloc 7 ! end\nword g 64 halloc hfree end\nword main f g end\n" write-scratch 2drop
    scratch l2s-in "memory2.sl --no-cache --check -W memory=all" args run err "" assert-str=
    "memory2.sl" "import hma.sl\nword main 64 halloc dup hfree hfree end\n" write-scratch 2drop
    scratch l2s-in "memory2.sl --no-cache --check" args run err "is freed twice" assert-contains
    scratch l2s-in "memory2.sl --no-cache --check -W no-memory" args run err "" assert-str=
    scratch l2s-in "memory2.sl --no-cache --check -W no-all" args run err "" assert-str=
    # (what is never freed only with it)
    "memory3.sl" "import stdlib.sl\nimport hma.sl\n[*] -> [*]\nword f 100 for i in 64 halloc i ! end end\nword main f 0 end\n" write-scratch 2drop
    scratch l2s-in "memory3.sl --no-cache --check" args run err "" assert-str=
    scratch l2s-in "memory3.sl --no-cache --check -W memory" args run err "in each round of the loop is never freed" assert-contains
    scratch l2s-in "memory2.sl --no-cache --check -W memory -W no-memory" args run err "" assert-str=
    scratch l2s-in "memory2.sl --no-cache --check -W memory --Werror" args run code 1 assert= err "error[warning-memory]" assert-contains
end

test "a callback's address takes nothing from the stack"
    "cb.sl" "import stdlib.sl\nimport hma.sl\nextern void qsort(void* base, long n, long size, void* cmp)\n[*, a:ptr | b:ptr] -> [* | c:int]\nword order let a b in a @ b @ - end end\ncallback int order(const void* a, const void* b)\n[*] -> [*]\nword f 16 halloc dup hfree 48 halloc let m in m 6 8 order.cb qsort m hfree end drop end\nword main f 0 end\n" write-scratch 2drop
    scratch l2s-in "cb.sl --no-cache --check -W memory" args run err "" assert-str=
end

test "memory=all says what was not followed"
    "part.sl" "import stdlib.sl\nimport lang/quot.sl\nword f let q in 1 q qcall end end\nword g 1 drop end\nword main q( drop ) f g 0 end\n" write-scratch 2drop
    scratch l2s-in "part.sl --no-cache --check -W memory=all" args run code 0 assert=
    err "[note] -W memory: 2 of 4 words were not followed (names with -v)\n" assert-contains
    scratch l2s-in "part.sl --no-cache --check -W memory=all -v" args run code 0 assert=
    err "[note] not followed: 'f' (" assert-contains
    err "part.sl:3): it runs code whose effect is not known (line 3: `qcall`)\n" assert-contains
    scratch l2s-in "part.sl --no-cache --check -W memory" args run code 0 assert= err "" assert-str=
end

test "the marks against the code"
    "memory=marks" "[* | n:int] -> [* | p:ptr]\nword a halloc end\n[* | n:int] -> [* | own p:ptr]\nword b halloc end\n[* | own p:ptr] -> [* | n:int]\nword c @ end\n[* | p:ptr] -> [*]\nword d hfree end\n[* | p:ptr] -> [* | own q:ptr]\nword e 8 + end\n[* | p:ptr] -> [*]\nword x_free hfree end\n[* | n:int] -> [* | tmp p:ptr]\nword h halloc end" told
    "3 'a': `p:ptr` is new memory that the caller has to free: mark it `own`\n7 'c': `p:ptr` is only used, and still the caller's: no `own`\n9 'd': `p:ptr` is freed by the word: mark it `own`\n11 'e': `q:ptr` is a part of an input: no `own`\n13 'x_free': `p:ptr` is freed by the word: mark it `own`\n15 'h': `p:ptr` is new memory that the caller has to free: `own`, not `tmp`\n" assert-str=
end

test "a value with a mark has its kind and its cells"
    "import str.sl\n[*] -> [*, own a:ptr | len:int]\nword gives \"ab\" str_copy end\n[*, tmp s:str | n:int] -> [* | n:int]\nword text nip nip end\n[* | own:any] -> [* | tmp:any]\nword own? end\n[*, own own:int | tmp:any] -> [*]\nword two 2drop end\n"
    let t tn in
        "marks.sl" t tn "word main \"ab\" 1 text own? drop 1 2 two gives str_free end\n" str_cat write-scratch 2drop
        scratch l2s-in "marks.sl --no-cache --check" args run code 0 assert= err "" assert-str=
        "marks.sl" t tn "word main 1 2 3 text drop\n gives own? ! end\n" str_cat write-scratch 2drop
        scratch l2s-in "marks.sl --no-cache --check" args run
        err "'text' takes s:str (ptr int), but gets (int int)" assert-contains
        "marks.sl" t tn "word main gives swap ! end\n" str_cat write-scratch 2drop
        scratch l2s-in "marks.sl --no-cache --check" args run
        err "'!' takes [addr value], but gets an int and a ptr" assert-contains
    end
end

const NOT_TOGETHER "core/control.sl lang/fn.sl async_uring.sl async_test.sl"

# An import of each module of the stdlib (not core/control.sl: it is other
# spellings of the compiler's own words; nor those that take another's place, or have main).
[* | own sb:ptr] -> [* | own sb:ptr]
word library
    library-files let sb l in
        l strlist_len for i in
            l i strlist_get let a n in
                NOT_TOGETHER split_ws a n strlist_contains? not if
                    sb "import " strbuf_append a n strbuf_append "\n" strbuf_append sb!
                end
            end
        end
        sb
    end
end

test "the stdlib says who frees it: no mark is missing, none is wrong"
    "library.sl" 4096 strbuf_new library "word main end\n" strbuf_append strbuf_detach write-scratch 2drop
    scratch l2s-in "library.sl --no-cache --check -W memory=marks" args run code 0 assert=
    256 strbuf_new err lines let sb sl in
        sl strlist_len for i in
            sl i strlist_get let a n in
                a n "[warning-memory-marks]: " index_of let k in
                    k 0 >= if
                        sl i 1 + strlist_get path_base let pa pn in
                            # (not there yet: the sources of sqlite and async)
                            pa pn "sqlite" starts_with? pa pn "async" starts_with? or pa pn "http_async" starts_with? or not if
                                sb pa pn strbuf_append " " strbuf_append a k + 24 + n k - 24 - strbuf_append "\n" strbuf_append sb!
                            end
                        end
                    end
                end
            end
        end
        sb strbuf_detach
    end
    "" assert-str=
end

# The .sl files of the repository's directory, not of those in it.
[*, list:ptr | dir:str] -> [* | list:ptr]
word programs-in
    let l dir:str in
        dir root-path listdir ignore let dl in
            dl dl_len for i in
                dl i dl_name ".sl" ends_with? if l dir dl i dl_name path_join strlist_push l! end
            end
            dl dl_free
        end
        l
    end
end

# What -W memory says of the programs.
[* | list:ptr] -> [*, addr:ptr | len:int]
word lost-in
    256 strbuf_new let l sb in
        l strlist_len for i in
            l i strlist_get let a n in
                l2s "--no-cache --check -W memory" args a n root-path cmd_arg run
            end
            err lines let sl in
                sl strlist_len for k in
                    sl k strlist_get "[warning-memory]" contains? if
                        sb sl k 1 + strlist_get trim strbuf_append " " strbuf_append sl k strlist_get strbuf_append "\n" strbuf_append sb!
                    end
                end
            end
        end
        sb strbuf_str
    end
end

# (in parts, which run beside each other)
[* | part:int] -> [*]
word library-part
    strlist_new library-files let part l from in
        from strlist_len for i in i 4 % part == if l "stdlib/" from i strlist_get str_cat strlist_push l! end end
        l lost-in "" assert-str=
    end
end

test "nothing of it in the stdlib, 1" 0 library-part end
test "nothing of it in the stdlib, 2" 1 library-part end
test "nothing of it in the stdlib, 3" 2 library-part end
test "nothing of it in the stdlib, 4" 3 library-part end

# (the parts of a tool are checked with its main.sl, those of tools/shared/ too)
test "nothing of it in the tools"
    strlist_new "tools" programs-in TOOL_FOLDERS split_ws let l dirs in
        dirs strlist_len for i in
            dirs i strlist_get "/main.sl" str_cat let p:str in p root-path exists? if l p strlist_push l! end end
        end
        l lost-in "" assert-str=
    end
end

test "nothing of it in the compiler and the examples"
    strlist_new "build.sl" strlist_push "selfhost/l2s.sl" strlist_push
    "examples examples/build_demo examples/mux examples/serve examples/tutorials" split_ws let dirs in
        dirs strlist_len for i in dirs i strlist_get programs-in end
    end
    lost-in "" assert-str=
end
