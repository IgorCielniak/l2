# tools/lev/comment - lines commented out and back (a part of tools/lev/main.sl): gc
# with a motion, gcc, gc in visual mode, :[range]comment.
#
# As vim's commentary does it: when each of the lines that have text is a
# comment, the signs are taken away, else each gets one (a comment among
# them a second one, so that the next gc gives back what was there).  The
# signs stand at the least indentation of the lines; empty lines and lines
# of spaces stay as they are.
#
# The sign is the file type's: comment-sign sets it for files by their
# extension or name (a script's words before lev's own), :set cms=SIGN for
# the files of the current one's type.

import stdlib.sl
import lang/short_circuit.sl
import lang/is.sl

global g_cm_types               # the signs (CmType records), the last ones first looked at

struct CmType
    field names ptr             # a strlist: extensions (".c"), file names ("Makefile")
    field left ptr              # what goes before the text, with its space
    field left_len i64
    field right ptr             # what goes after it, "" for a sign to the line's end
    field right_len i64
end

# The comment sign of the files with these extensions (".c .h") or names
# ("Makefile"), between spaces: "//", or with %s for the text, "/* %s */".
# "" for files that have no comments.
[*, names:ptr, names_len:int, sign:ptr | sign_len:int] -> [*]
word comment-sign
    let na nn sa sn in
        g_cm_types @ 0 == if 64 da_new g_cm_types! end
        CmType.size halloc as CmType let t:CmType in
            na nn split_ws t.names!
            sa sn "%s" index_of let at in
                at 0 < if sa sn "" else sa at sa at + 2 + sn at - 2 - end
                let la ln ra rn in
                    la ln trim ra rn trim let xa xn ya yn in
                        xn if xa xn " " str_cat else "" str_copy end t.left_len! t.left!
                        yn if " " ya yn str_cat else "" str_copy end t.right_len! t.right!
                    end
                end
            end
            g_cm_types @ t da_push g_cm_types!
        end
    end
end

# The signs lev knows.
[*] -> [*]
word cm-defaults
    ".sl .py .pyi .pyx .sh .bash .zsh .fish .rb .pl .pm .r .R .jl .nim .ex .exs .cr .tcl .awk .sed .mk .mak .cmake .yml .yaml .toml .conf .cfg .ps1 .nix .tf .hcl .graphql .gql .coffee .properties .bzl .bazel .desktop .service .env .po .gd .s .S .gnuplot .ninja .just" "#" comment-sign
    "Makefile makefile GNUmakefile Dockerfile Containerfile CMakeLists.txt Gemfile Rakefile Vagrantfile Justfile justfile BUILD WORKSPACE .bashrc .bash_profile .bash_aliases .profile .zshrc .zshenv .gitignore .gitattributes .gitconfig .gitmodules .dockerignore .editorconfig .env .inputrc .tmux.conf .clang-format .clangd fstab hosts crontab" "#" comment-sign
    ".c .h .cc .cpp .cxx .c++ .hpp .hh .hxx .h++ .m .mm .ino .rs .go .java .js .jsx .mjs .cjs .ts .tsx .mts .cts .kt .kts .swift .scala .dart .cs .fs .fsx .fsi .php .zig .d .v .sv .proto .gradle .groovy .scss .sass .less .jsonc .json5 .glsl .vert .frag .comp .hlsl .wgsl .metal .cu .cl .sol .odin .pas .pp .typ .dot .gv .qml .rc .y .l" "//" comment-sign
    ".lua .sql .hs .elm .ada .adb .ads .vhd .vhdl .purs .agda .applescript .dhall" "--" comment-sign
    ".asm .nasm .inc .lisp .lsp .el .clj .cljs .cljc .edn .scm .ss .rkt .fnl .ini .ahk .reg .ll" ";" comment-sign
    ".tex .sty .cls .bib .erl .hrl .pro .ps .mat" "%" comment-sign
    ".vim .vimrc _vimrc .exrc" "\"" comment-sign
    ".vb .vbs .bas" "'" comment-sign
    ".f90 .f95 .f03 .f08" "!" comment-sign
    ".bat .cmd" "REM" comment-sign
    ".rst" ".." comment-sign
    ".css" "/* %s */" comment-sign
    ".ml .mli .mll .mly .sml .thy" "(* %s *)" comment-sign
    ".j2 .jinja .jinja2" "{# %s #}" comment-sign
    ".html .htm .xhtml .xml .xsl .xslt .xsd .xaml .svg .plist .vue .svelte .md .markdown .csproj .fxml .ui" "<!-- %s -->" comment-sign
end

# The buffer's file's name and its extension (parts of its path).
[* | buf:Buf] -> [*, name:ptr, name_len:int, ext:ptr | ext_len:int]
word cm-file
    Buf.tb@ tb_path path_base 2dup path_ext
end

# The buffer's file's signs: those for its name, else for its extension; a
# script's, that "#!" starts, has `#`.  0: none known.
[* | buf:Buf] -> [* | t:any]
word cm-type
    dup cm-file let b fa fn ea en in
        fn if
            g_cm_types @ da_len for i in
                g_cm_types @ g_cm_types @ da_len 1 - i - da_get let t:CmType in
                    t.names@ fa fn strlist_index_of 0 >= en if t.names@ ea en strlist_index_of 0 >= or end if t ret end
                end
            end
        end
        b Buf.tb@ dup tb_len 1 > if dup 0 tb_byte 35 == swap 1 tb_byte 33 == and else drop 0 end if g_cm_types @ 0 da_get else 0 end
    end
end

# In an L2 file: whether the line is in an :asm body (nasm's, whose
# comments start with `;`).
[* | line:int] -> [* | bool]
word cm-asm?
    let l in
        l 4000 min for i in
            l 1 - i - ltext let a n in
                -1
                a n ":asm " index_of let at in
                    at 0 >= if
                        drop a at + n at - 125 index_of_byte 0 <
                    elif a n "}" starts_with? a n "word " starts_with? or a n "end" starts_with? or if
                        drop 0
                    end
                end
                a n str_free
                dup 0 >= if ret end drop
            end
        end
        0
    end
end

# Where a line's text starts and ends, without the spaces and tabs around it.
[*, addr:ptr | len:int] -> [*, start:any | end:any]
word cm-text
    0 let a n s in
        while s n < and-if a s + u8@ is? [32 | 9] end do 1 s+! end
        while n s > and-if a n + 1 - u8@ is? [32 | 9] end do -1 n+! end
        s n
    end
end

# How much of the text, a comment, is its sign: the bytes before what it
# says and after it; 0 0 for a text that is no comment (a sign without its
# space does as well).
[*, text:ptr, text_len:int, l:ptr, l_len:int, r:ptr | r_len:int] -> [*, before:int | after:int]
word cm-ends
    let a n la ln ra rn in
        ln if a n la ln starts_with? not if -1 ln+! end end
        rn if a n ra rn ends_with? not if 1 ra+! -1 rn+! end end
        a n la ln starts_with? a n ra rn ends_with? and n ln rn + >= and if ln rn else 0 0 end
    end
end

# The text (taken) with the signs in it numbered one higher (dir 1: a `*/`
# in a comment would end it, `*1/` does not) or lower (-1); right: the sign is
# the one after the text (`*/`, `-->`), else the one before it.
[*, addr:ptr, len:int, sign:ptr, sign_len:int, right:int | dir:int] -> [*, addr:ptr | len:int]
word cm-nest
    let a n sa sn right dir in
        sa sn trim sn! sa!
        sn 2 < if a n ret end
        # (the number goes before the first sign's last byte, after the other's first)
        right if 1 else sn 1 - end let cut in
            n 16 + strbuf_new 0 let sb i in
                while i n < do
                    a i + n i - sa cut starts_with? if
                        i cut + 0 let j num in
                            while j n < and-if a j + u8@ is? [48..57] end do num 10 * a j + u8@ 48 - + 999999 min num! 1 j+! end
                            a j + n j - sa cut + sn cut - starts_with? if
                                sb sa cut strbuf_append num dir + 0 max dup if strbuf_append_int else drop end sa cut + sn cut - strbuf_append drop
                                j sn cut - + i! continue
                            end
                        end
                    end
                    sb a i + u8@ strbuf_append_char drop
                    1 i+!
                end
                a n str_free sb strbuf_detach
            end
        end
    end
end

# The text (freed) in place of the len bytes at pos.
[*, pos:int, len:int, text:ptr | text_len:int] -> [*]
word cm-replace let p k a n in ctb p k a n tb_replace a n str_free end end

# The line made a comment, its sign at the byte indent of it (back 0), or
# the comment's sign taken away (1).
[*, line:int, l:ptr, l_len:int, r:ptr, r_len:int, indent:int | back:int] -> [*]
word cm-line
    let l la ln ra rn ind back in
        l ltext let a n in
            a n cm-text let s e in
                s e != if
                    l lstart let at in
                        back if
                            a s + e s - la ln ra rn cm-ends let b f in
                                rn 0 == if
                                    at s + b del
                                else
                                    a s + b + e s - b - f - str_copy la ln 0 -1 cm-nest ra rn 1 -1 cm-nest
                                    let ta tn in at s + e s - ta tn cm-replace end
                                end
                            end
                        elif rn 0 == if
                            at ind + la ln ins
                        else
                            a ind + e ind - str_copy la ln 0 1 cm-nest ra rn 1 1 cm-nest let ta tn in
                                la ln ta tn str_cat ta tn str_free let xa xn in
                                    xa xn ra rn str_cat xa xn str_free let ya yn in at ind + e ind - ya yn cm-replace end
                                end
                            end
                        end
                    end
                end
            end
            a n str_free
        end
    end
end

# What gc does with the lines: 1 when each that has text is a comment; the
# indentation all of these share, in bytes.  -1 0 when none has text.
[*, first:int, last:int, l:ptr, l_len:int, r:ptr | r_len:int] -> [*, back:int | indent:any]
word cm-look
    -1 0 0 0 let l1 l2 la ln ra rn back ind ia in_ in
        l2 l1 - 1 + for i in
            l1 i + ltext let a n in
                a n cm-text let s e in
                    s e != if
                        back 0 < if
                            1 back! s ind! a s str_copy in_! ia!
                        else
                            0 while dup ind s min < and-if a over + u8@ ia 2 pick + u8@ == end do 1 + end ind!
                        end
                        a s + e s - la ln ra rn cm-ends + 0 == if 0 back! end
                    end
                end
                a n str_free
            end
        end
        back 0 >= if ia in_ str_free end
        back ind
    end
end

# The lines (from 0) commented out, or back when all of them are comments,
# as gc does; the cursor stays at its character.
[*, first:int | last:int] -> [*]
word comment-lines
    let l1 l2 in
        cbuf cm-type as CmType let t:CmType in
            t 0 == or-if t.left_len@ 0 == end if
                "no comment sign is known for this file (:set cms=SIGN)" say-err ret
            end
            t.left@ t.left_len@
            cbuf lsp-ext ".sl" streq if l1 cm-asm? if 2drop "; " end end
            let la ln in
                l1 l2 la ln t.right@ t.right_len@ cm-look let back ind in
                    back 0 < if ret end
                    cline cpos over lstart - cpos 2 pick lend swap - let cl col off in
                        l2 l1 - 1 + for i in l1 i + la ln t.right@ t.right_len@ ind back cm-line end
                        cl l1 >= cl l2 <= and col ind >= and if
                            # (as far from the line's end as it was)
                            cl lend off - t.right_len@ back if + else - end cl lstart ind + max cpos!
                        end
                    end
                end
            end
        end
    end
end

# The operator: the lines, then the cursor on the first of them.
[*, first:int | last:int] -> [*]
word cm-op
    let l1 l2 in
        l1 l2 comment-lines
        cline l1 != if l1 first-nonblank cpos! end
    end
end

# gc after an operator or in visual mode's place of a motion: the comment
# lines around the cursor (gcgc takes their signs away, dgc deletes them).
[*] -> [* | pos:any]
word cm-object
    cbuf cm-type as CmType let t:CmType in
        t 0 == if -1 ret end
        q( let t:CmType l in
            l l t.left@ t.left_len@ t.right@ t.right_len@ cm-look drop 1 ==
        end ) let is in
            t cline is qcall not if -1 ret end
            cline cline let l1 l2 in
                while l1 0 > and-if t l1 1 - is qcall end do -1 l1+! end
                while l2 1 + nlines < and-if t l2 1 + is qcall end do 1 l2+! end
                g_mkind MK_LINE ! l1 lstart g_tstart! l2 lstart
            end
        end
    end
end

# The current file's sign as :set cms= takes it.
[* | sb:ptr] -> [* | sb:ptr]
word cm-shown
    cbuf dup if cm-type end as CmType let sb t:CmType in
        t if sb t.left@ t.left_len@ trim strbuf_append t.right_len@ if "%s" strbuf_append t.right@ t.right_len@ trim strbuf_append end drop end
        sb
    end
end

# :set cms=SIGN: the sign of the files of the current one's type (its
# extension, or its name).
[*, addr:ptr | len:int] -> [*]
word cm-set
    let a n in
        cbuf cm-file let fa fn ea en in
            fn 0 == if "the file has no name, so no type to set the sign for" say-err ret end
            en if ea en else fa fn end a n comment-sign
        end
    end
end

# :[range]comment: the lines commented out, or back.
[*] -> [*]
word ex-comment ex-range cm-op end command "comment"

[*] -> [*]
word cm-keys
    KM_NORMAL "gc" q( CM_OP start-op ) key-map
    KM_VISUAL "gc" q( CM_OP v-op ) key-map
    KM_MOTION "gc" q( cm-object ) key-map
end

[*] -> [*]
word cm-cmd-docs
    "comment" ":[range]comment" "comment the lines out, or back when all of them are comments (as gc)" doc-cmd
end
