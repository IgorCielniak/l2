# The compiler's memory after a program's first imports, and before the place
# that was edited last, kept by the build cache
# (selfhost/l2s_prefix.sl): a compile that goes on from it gives the assembly
# and the messages of a compile from nothing, whatever was edited; and it is
# used where it should be, and not where it must not.
#
# L2_PREFIX_IMAGE=wait has l2s end after the image it makes is written.
#
#   selfhost/l2s tools/l2tests/test_import_image.sl -o build/l2tests/test_import_image
#   build/l2tests/test_import_image

import ./tools_support.sl

# (enough imports to be worth an image, then definitions, and late imports: one
# long enough to be worth another image, and a short one)
[*] -> [*, ptr | int]
word head-text "# a program\nimport stdlib.sl\nimport process.sl\nimport json.sl # the third\nimport part.sl\n" end
[*] -> [*, ptr | int]
word middle-text "\nconst K 5\nstruct Pt\n    field x int\n    field y int\nend\nword early K 2 * end\n" end
[*] -> [*, ptr | int]
word late-text "import big.sl\nimport late.sl\n" end
# (the text is compared with the one before by 4096 bytes: the tail is in others
# than the middle)
[*] -> [*, ptr | int]
word pad-text "# more of the program, 64 bytes a line, which is not edited ever\n" 130 str_repeat end
[*] -> [*, ptr | int]
word main-text "\nword main early part + puti cr 0 end\n" end

# The kernel can tell which pages of l2s are in use (PAGEMAP_SCAN, Linux 6.7),
# as l2s asks it: without that there are no images.
[*] -> [* | bool]
word pagemap-scan?
    "/proc/self/pagemap\0" drop 0x80000 0 syscall.open
    dup 0 < if drop 0 ret end
    14 8 * alloc
    let pm q in
        q 112 0 memset
        q 96 ! q 16 + 0x400000 ! q 24 + 0x401000 ! q 80 + 0x18 !
        pm 0xC0606610 q syscall.ioctl 0 >=
        q 112 free
        pm syscall.close drop
    end
end

# The files the program imports; the test is skipped where there are no images.
[*] -> [*]
word write-files
    pagemap-scan? not if "images need Linux 6.7 (PAGEMAP_SCAN)" skip-test end
    "part.sl" "word part 1 end\n" write-scratch 2drop
    "late.sl" "word late 1 end\n" write-scratch 2drop
    "big.sl" "# a line of a long file that has nothing to say, but is read: 0123456789\n" 1500 str_repeat
    "word big 1 end\n" str_cat write-scratch 2drop
end

# p.sl: the imports, the middle, the late import, main and the tail.
[*, middle:ptr, middle_len:int, tail:ptr | tail_len:int] -> [*]
word write-source
    let m mn t tn in
        "p.sl" head-text m mn str_cat late-text str_cat pad-text str_cat main-text str_cat t tn str_cat write-scratch 2drop
    end
end

# p.sl built with images, those it makes written when it ends.
[*, options:ptr | options_len:int] -> [*]
word compile
    let o on in
        "p.sl --temp-dir t -o x " o on str_cat comp-cmd
        "L2_CACHE_DIR" "c" scratch-path cmd_env "L2_PREFIX_IMAGE" "wait" cmd_env run
    end
end

# What the build printed, without the line about the output.
[*] -> [*, addr:ptr | len:int]
word told
    out+err "[info] " index_of
    let i in
        out+err i 0 < if ret end
        drop i
    end
end

# Built with images and from nothing: the same status, messages and assembly.
[*, options:ptr | options_len:int] -> [*]
word same-as-new
    let o on in
        "t/p.asm" scratch-path drop syscall.unlink drop
        o on compile
        told code
        let ta tn tc in
            "p.sl --temp-dir n -o y --no-cache " o on str_cat comp-cmd run
            code tc assert=
            ta tn told assert-str=
            tc 0 == if "t/p.asm" read-scratch "n/p.asm" read-scratch streq assert-true end
        end
    end
end

global image-n
global image-new

# A walk's visitor: counts the images, and those used or made since ages.
[*, path:ptr, path_len:int | type:any] -> [*]
word image-in?
    drop
    let p pn in
        p pn ".image" ends_with? not if ret end
        image-n 1 +!
        p pn file_mtime ignore 2000000 > if image-new 1 +! end
    end
end

[*] -> [* | n:int]
word images
    0 image-n! 0 image-new!
    "c" scratch-path q( image-in? ) walk ignore
    image-n @
end

[*, path:ptr, path_len:int | type:any] -> [*]
word age-image
    drop
    let p pn in p pn ".image" ends_with? if p pn 1000000 set-mtime end end
end

# Every image last used long ago.
[*] -> [*]
word age "c" scratch-path q( age-image ) walk ignore end

# How many images were used or made since age.
[*] -> [* | n:int]
word used images drop image-new @ end

# Three compiles: the images are there (the one before an edit is made at the
# second edit of the place).
[*] -> [*]
word start
    write-files
    middle-text "" write-source "" compile
    code 0 assert=
    images 0 assert=
    middle-text "word a0 1 end\n" write-source "" same-as-new
    images 1 assert=
    middle-text "word a1 1 end\n" write-source "" same-as-new
    images 2 assert=
    age
end

test "an edit at the end goes on from before it"
    start
    middle-text "word a2 \"two\" puts end\n" write-source "" same-as-new
    used 1 assert=
    "x" exe-out "11\n" assert-str=
end

test "an edit in the middle goes on from the first imports, and the other image is made again"
    start
    "\nconst K 7\nword early K 2 * end\n" "word a1 1 end\n" write-source "" same-as-new
    used 1 assert=
    "x" exe-out "15\n" assert-str=
    "\nconst K 7\nword early K 2 * end\n" "word a2 3 end\n" write-source "" same-as-new
    "\nconst K 7\nword early K 2 * end\n" "word a3 3 end\n" write-source "" same-as-new
    used 2 assert=
    age
    "\nconst K 7\nword early K 2 * end\n" "word a4 4 end\n" write-source "" same-as-new
    used 1 assert=
end

test "an edit of a file imported first goes on from before its import"
    start
    "part.sl" "word part 2 end\n" write-scratch 2drop
    "" same-as-new
    used 0 assert=
    "x" exe-out "12\n" assert-str=
    "part.sl" "word part 4 end\n" write-scratch 2drop
    "" same-as-new
    used 1 assert=
    "part.sl" "word part 3 end\n" write-scratch 2drop
    age
    "" same-as-new
    used 1 assert=
    "x" exe-out "13\n" assert-str=
end

test "an edit of a file imported late goes on from before its import"
    start
    "late.sl" "word late 2 end\nword later 3 end\n" write-scratch 2drop
    "" same-as-new
    # (the last form before the program's end is that import)
    used 1 assert=
    age
    "late.sl" "word late 2 end\nword later 4 end\n" write-scratch 2drop
    middle-text "word a1 later end\n" write-source "" same-as-new
    used 1 assert=
    # (one that a file imported there imports)
    "deep.sl" "word deep 5 end\n" write-scratch 2drop
    "late.sl" "import deep.sl\nword later deep end\n" write-scratch 2drop
    "" same-as-new
    "deep.sl" "word deep 6 end\n" write-scratch 2drop
    age
    "" same-as-new
    used 1 assert=
end

test "the image's places in memory are taken"
    # (without random places the heap is where the image's is)
    start
    0xffffffff syscall.personality let was in
        was 0x40000 bor syscall.personality drop
        middle-text "word anew 1 end\n" write-source
        "" same-as-new
        was syscall.personality drop
    end
    middle-text "word anew 2 end\n" write-source
    "" same-as-new
end

test "imported files written again with the text they had"
    start
    3 for i in
        write-files
        "word anew " i int>str str_cat " end\n" str_cat
        let t tn in middle-text t tn write-source end
        "" same-as-new
        used 1 assert=
        age
        # (and what was compiled so is kept: nothing to do the next time)
        "" compile ok
        used 0 assert=
    end
end

test "flags lines: their options are taken once, and others are another program"
    write-files
    "flags \"-D ONE\"\n"
    let f fn in
        f fn middle-text str_cat "word a1 1 end\n" write-source "" same-as-new
        f fn middle-text str_cat "word a2 1 end\n" write-source "" same-as-new
        f fn middle-text str_cat "word a0 1 end\n" write-source "" same-as-new
        images 2 assert=
        age
        f fn middle-text str_cat "word a3 1 end\n" write-source "" same-as-new
        used 1 assert=
        # (another option, and one after the place)
        "flags \"--no-dce\"\n" middle-text str_cat "word a4 1 end\n" write-source "" same-as-new
        f fn middle-text str_cat "word a4 1 end\nflags \"--no-dce\"\n" write-source "" same-as-new
        f fn middle-text str_cat "word a5 1 end\nflags \"--no-dce\"\n" write-source "" same-as-new
        f fn middle-text str_cat "word a6 1 end\nflags \"--no-dce\"\n" write-source "" same-as-new
        f fn middle-text str_cat "word a6 1 end\n" write-source "" same-as-new
        "x" exe-out "11\n" assert-str=
    end
end

# (lib.sl defines what the program asks for before it imports it: the answer stays
# no when the compile goes on from after the import)
test "ifdef and define: answered as the program is read first, and others are another program"
    write-files
    "lib.sl" "define LATER\nword lib 7 end\n" write-scratch 2drop
    "define MINE\nifdef MINE\nimport lib.sl\nendif\nifdef LATER\nword asked 1 end\nelsedef\nword asked 2 end\nendif\n" middle-text str_cat
    let m mn in
        m mn "word a1 asked end\n" write-source "" same-as-new
        m mn "word a2 asked end\n" write-source "" same-as-new
        m mn "word a3 asked end\n" write-source "" same-as-new
        images 2 assert=
        age
        m mn "word a4 asked end\nifdef LATER\nword b4 1 end\nendif\n" write-source "" same-as-new
        m mn "word a5 asked end\nifdef LATER\nword b4 1 end\nendif\n" write-source "" same-as-new
        m mn "word a6 asked end\nifdef LATER\nword b4 1 end\nendif\n" write-source "" same-as-new
        m mn "word a8 asked end\nifdef LATER\nword b4 1 end\nendif\n" write-source "" same-as-new
        age
        m mn "word a7 asked end\nifdef LATER\nword b4 1 end\nendif\n" write-source "" same-as-new
        used 1 assert=
        m mn "word a7 asked end\nifndef LATER\nword b4 1 end\nendif\n" write-source "" same-as-new
        m mn "word a7 asked end\ndefine MORE\nifdef MORE\nword c4 b4 end\nword b4 1 end\nendif\n" write-source "" same-as-new
        "x" exe-out "11\n" assert-str=
    end
end

# The compile tells that about its images.
[*, options:ptr, options_len:int, text:ptr | text_len:int] -> [*]
word why-told
    let o on t tn in
        "p.sl --temp-dir t -o x " o on str_cat comp-cmd
        "L2_CACHE_DIR" "c" scratch-path cmd_env "L2_PREFIX_IMAGE" "why" cmd_env run ok
        out+err t tn index_of 0 < if t tn out+err assert-str= end
    end
end

test "L2_PREFIX_IMAGE=why and -v 1 tell of the images, and why there is none"
    write-files
    middle-text "word a1 1 end\n" write-source
    "" "[v1] image: none used: none is written yet\n" why-told
    middle-text "word a2 1 end\n" write-source
    "-v 1" "[v1] image: none written before line 5: -v (a compile without it writes one)\n" why-told
    middle-text "word a3 1 end\n" write-source "" compile ok
    middle-text "word a4 1 end\n" write-source
    "-v 1" "[v1] image: none used: -v (a compile without it goes on from an image)\n" why-told
    middle-text "word a5 1 end\n" write-source
    "" "[v1] image: used: goes on from line 13\n" why-told
    "part.sl" "word part 5 end\n" write-scratch 2drop
    "" "part.sl changed\n" why-told
    "part.sl" "word part 1 end\n" write-scratch 2drop
    "import lang/enum.sl\nword early 9 end\n" "" write-source
    "" "[v1] image: none used: the program's text before its place is another\n" why-told
end

# What is put at the program's end is there after what follows the place too.
test "quotations before the place"
    start
    "\nword five q( 5 ) qcall end\nword early q( five 5 + ) qcall end\n"
    let m mn in
        m mn "word a1 q( 1 ) qcall end\n" write-source "" same-as-new
        m mn "word a2 q( 2 ) qcall end\n" write-source "" same-as-new
        m mn "word a0 q( 2 ) qcall end\n" write-source "" same-as-new
        images 2 assert=
        age
        m mn "word a3 q( 3 ) qcall end\nword a4 q( q( 4 ) qcall ) qcall end\n" write-source "" same-as-new
        used 1 assert=
        "x" exe-out "11\n" assert-str=
    end
end

test "a file that comes first on the import path now"
    start
    "process.sl" "word mine 1 end\n" write-scratch 2drop
    middle-text "word a6 6 end\n" write-source "" same-as-new
    used 0 assert=
    middle-text "word a7 6 end\n" write-source "" same-as-new
    # (the one made before its import)
    used 1 assert=
end

test-each "errors and warnings are those of a compile from nothing" (
    "word bad 1\nconst Q 5\nend\n"
) (
    "word bad \"never closed\n"
) (
    "word bad nosuchword end\nword main2 bad end\n"
) (
    "word early 5 end\n"
) (
    "word bad `never closed\n"
) (
    "word __p 5 end\nword usesp __p end\n"
) (
    "private\nword hid 5 end\nend\nword usesh hid end\n"
) (
    "ifdef NOPE\nword gone 1 end\nendif\n"
) (
    "word d 1 if defer \"d\" puts end end 5 drop end\n"
)
    let t tn in
        start
        middle-text t tn write-source "" same-as-new
        middle-text t tn "word anew 1 end\n" str_cat write-source "" same-as-new
        middle-text "word fine 1 end\n" write-source "" same-as-new
        "x" exe-out "11\n" assert-str=
    end
end

# What was told before the place is told again, what comes after it is found anew.
test "warnings before the place and after it"
    start
    "\nword early 0 @ drop end\nword twice 1 end\nword twice 2 end\n"
    let m mn in
        m mn "word a2 1 end\n" write-source "" same-as-new
        m mn "word a0 1 end\n" write-source "" same-as-new
        m mn "word a1 1 end\n" write-source "" same-as-new
        age
        m mn "word a3 0 @ drop end\n" write-source "" same-as-new
        used 1 assert=
        err "at address 0" count_of 2 assert=
        err "redefining word twice" count_of 1 assert=
        err "2 warning(s) emitted" assert-contains
        # (an error after them, and no warning any more)
        m mn "word a4 0 @ drop nosuchword end\n" write-source "" same-as-new
        m mn "word a5 1 end\n" write-source "" same-as-new
        err "1 warning(s) emitted" assert-contains
    end
end

# Names made private in the middle: the text before the late import is another.
test "a name that becomes private"
    start
    "\nword __k 5 end\nword early __k 2 * end\n" "" write-source "" same-as-new
    "\nword __k 5 end\nword early __k 2 * end\n" "word __z 5 end\nword z __z end\n" write-source "" same-as-new
    "\nword __k 5 end\nword early __k 2 * end\n" "word z 5 end\n" write-source "" same-as-new
    "x" exe-out "11\n" assert-str=
end

# Code run before the last import that asks for what follows it: its answer is
# of this text.
test "compile-time code that looks past the last import"
    write-files "part.sl" "word part 0 end\n" write-scratch 2drop
    "\nword left ct-parser-remaining let n in `$(n)` emit end end immediate\nword early left end\n"
    let m mn in
        m mn "" write-source "" same-as-new
        m mn "word b1 1 end\n" write-source "" same-as-new
        m mn "word b1 1 end\nword b2 1 2 3 2drop drop end\n" write-source "" same-as-new
        m mn "word b1 1 end\nword b2 1 2 3 2drop drop end\nword b3 end\n" write-source "" same-as-new
        # (the first imports' only)
        images 1 assert=
    end
end

test "other options, other images"
    start
    middle-text "word c1 1 end\n" write-source "-O3" same-as-new
    used 0 assert=
    middle-text "word c0 1 end\n" write-source "-O3" same-as-new
    middle-text "word c2 1 end\n" write-source "-O3" same-as-new
    images 4 assert=
    age
    middle-text "word c3 1 end\n" write-source "" same-as-new
    used 1 assert=
end

global spoil-at

# The image cut to spoil-at bytes, or (less than 0) the byte there changed.
[*, path:ptr, path_len:int | type:any] -> [*]
word spoil-image
    drop
    let p pn in
        p pn ".image" ends_with? not if ret end
        p pn file_read ignore
        let a n in
            spoil-at @ 0 >= if
                p pn a spoil-at @ n min file_write ignore
            else
                0 spoil-at @ - n 1 - min
                let k in a k + dup u8@ 1 bxor u8! end
                p pn a n file_write ignore
            end
        end
    end
end

test-each "an image cut off or damaged is not used" ( 0 ) ( 100 ) ( 4096 ) ( 9000 ) ( 1000000 ) ( -8 ) ( -5000 ) ( -3000000 ) ( -99000000 )
    let at in
        start
        at spoil-at!
        "c" scratch-path q( spoil-image ) walk ignore
        age
        middle-text "word e1 1 end\n" write-source "" same-as-new
        "x" exe-out "11\n" assert-str=
        # (made again)
        middle-text "word e2 1 end\n" write-source "" same-as-new
        "x" exe-out "11\n" assert-str=
    end
end

test "two compiles at once"
    start
    middle-text "word g1 \"g\" puts end\n" write-source
    "for i in 1 2; do \"$0\" p.sl --temp-dir t$i -o x$i >o$i 2>&1 & done; wait; cmp t1/p.asm t2/p.asm && ./x1 && ./x2"
    let s sn in
        "sh" cmd_new "-c" cmd_arg s sn cmd_arg compiler-path cmd_arg
        scratch cmd_cwd "L2_CACHE_DIR" "c" scratch-path cmd_env run ok
    end
    out "11\n11\n" assert-str=
    "" same-as-new
end

test "L2_PREFIX_IMAGE=off, --no-cache and a small limit: no images"
    write-files
    middle-text "" write-source "" compile
    middle-text "word h1 1 end\n" write-source
    "p.sl --temp-dir t -o x" comp-cmd "L2_CACHE_DIR" "c" scratch-path cmd_env "L2_PREFIX_IMAGE" "off" cmd_env run ok
    middle-text "word h2 1 end\n" write-source "--no-cache" compile ok
    images 0 assert=
    middle-text "word h3 1 end\n" write-source
    "p.sl --temp-dir t -o x" comp-cmd "L2_CACHE_DIR" "c" scratch-path cmd_env "L2_PREFIX_IMAGE" "wait" cmd_env
    "L2_CACHE_MAX_MB" "4" cmd_env run ok
    images 0 assert=
end

test "L2_PREFIX_IMAGE=check"
    start
    middle-text "word i1 \"i\" puts end\n" write-source
    "p.sl --temp-dir t -o x" comp-cmd "L2_CACHE_DIR" "c" scratch-path cmd_env "L2_PREFIX_IMAGE" "check" cmd_env run ok
    used 1 assert=
    "x" exe-out "11\n" assert-str=
end
