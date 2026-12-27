# test_lev_comment - lines commented out and back in lev (tools/lev_comment.sl:
# gc, gcc, :comment), without a terminal: the file the keys leave.

import ./tools_support.sl

global g_lev_tool           # the editor this test built (a path), or 0

# The editor run on the file with the text and the keys; `out` is the screen.
[*, name:ptr, name_len:int, text:ptr, text_len:int, keys:ptr | keys_len:int] -> [*]
word lev-on
    let na nn ta tn ka kn in
        na nn ta tn write-scratch 2drop
        "init.sl" "\".foo\" \"@@\" comment-sign \".bar\" \"<< %s >>\" comment-sign\n" write-scratch 2drop
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "--screen" cmd_arg "14x90" cmd_arg "-u" cmd_arg "init.sl" cmd_arg "--keys" cmd_arg ka kn cmd_arg
        na nn cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        scratch cmd_cwd run ok
    end
end

# The file the keys, then :w, leave.
[*, name:ptr, name_len:int, text:ptr, text_len:int, keys:ptr, keys_len:int, expected:ptr | expected_len:int] -> [*]
word leaves
    let na nn ta tn ka kn ea en in
        na nn ta tn ka kn "\e:w\r" str_cat lev-on
        na nn read-scratch ea en assert-str=
    end
end

const CODE "word a
    1

      2
  	
end
"

test "gcc, a count, a motion, an object, visual mode: the sign at the least indentation, empty lines alone"
    "a.sl" CODE "jgcc" "word a\n    # 1\n\n      2\n  \t\nend\n" leaves
    "a.sl" CODE "j4gcc" "word a\n    # 1\n\n    #   2\n  \t\nend\n" leaves
    "a.sl" CODE "jgc2j" "word a\n    # 1\n\n    #   2\n  \t\nend\n" leaves
    "a.sl" CODE "jjjkkgcip" "# word a\n#     1\n\n      2\n  \t\nend\n" leaves
    "a.sl" CODE "jVjjgc" "word a\n    # 1\n\n    #   2\n  \t\nend\n" leaves
    "a.sl" CODE "jlv2jgc" "word a\n    # 1\n\n    #   2\n  \t\nend\n" leaves
    "a.sl" CODE 8 strbuf_new "jl" strbuf_append 22 strbuf_append_char "2jgc" strbuf_append strbuf_str "word a\n    # 1\n\n    #   2\n  \t\nend\n" leaves
    "a.sl" CODE "gcG" "# word a\n#     1\n\n#       2\n  \t\n# end\n" leaves
    "a.sl" CODE ":2,4comment\r" "word a\n    # 1\n\n    #   2\n  \t\nend\n" leaves
end

test "again: back, also signs without a space; a block of both is commented as a whole and given back"
    "a.sl" CODE "gcGgcG" CODE leaves
    "a.sl" "#a\n  # b\n" "gcj" "a\n  b\n" leaves
    "a.sl" "a\n# b\n" "gcj" "# a\n# # b\n" leaves
    "a.sl" "a\n# b\n" "gcjgcj" "a\n# b\n" leaves
    "a.sl" "\n  \n" "gcj" "\n  \n" leaves
    # the comment around the cursor
    "a.sl" "a\n# b\n#c\n d\n" "jgcgc" "a\nb\nc\n d\n" leaves
    "a.sl" "a\n# b\n#c\n d\n" "jdgc" "a\n d\n" leaves
    "a.sl" "a\n# b\n" "gcgc" "a\n# b\n" leaves
end

test ". repeats it, one u takes it back, every cursor does it"
    "a.sl" "a\nb\nc\nd\n" "gccj." "# a\n# b\nc\nd\n" leaves
    "a.sl" "a\nb\nc\nd\n" "gcjjj." "# a\n# b\n# c\n# d\n" leaves
    "a.sl" "a\nb\nc\nd\n" "gcGu" "a\nb\nc\nd\n" leaves
    "a.sl" "a\nb\nc\nd\n" "gcGuu" "a\nb\nc\nd\n" leaves
    "a.sl" "a\nb\nc\nd\n" "jgcckgcGu" "a\n# b\nc\nd\n" leaves
end

test "the cursor stays at its character"
    "a.sl" "abc def\n" "wgccx" "# abc ef\n" leaves
    "a.sl" "# abc def\n" "wwgccx" "abc ef\n" leaves
    "a.sl" "    abc\n" "gccx" "   # abc\n" leaves
    "a.css" "abc def\n" "wgccx" "/* abc ef */\n" leaves
    "a.css" "/* abc def */\n" "wwgccx" "abc ef\n" leaves
    "a.sl" "abc\ndef\n" "jlgckx" " abc\n# def\n" leaves
end

test "each file type has its sign; a comment in a comment that has an end"
    "a.c" "a\n" "gcc" "// a\n" leaves
    "a.lua" "a\n" "gcc" "-- a\n" leaves
    "a.asm" "a\n" "gcc" "; a\n" leaves
    "a.html" "<a>\n" "gcc" "<!-- <a> -->\n" leaves
    "a.html" "<!--<a>-->\n" "gcc" "<a>\n" leaves
    "Makefile" "a:\n" "gcc" "# a:\n" leaves
    "tool" "#!/bin/sh\nls\n" "jgcc" "#!/bin/sh\n# ls\n" leaves
    "a.css" "a /* b */ c\n" "gcc" "/* a /1* b *1/ c */\n" leaves
    "a.css" "a /* b */ c\n" "gccgcc" "a /* b */ c\n" leaves
    "a.css" "a /* b */ c\nd\n" "gccVjgcVjgcgcc" "a /* b */ c\nd\n" leaves
    "a.html" "<!-- b -->\nc\n" "gcjgcj" "<!-- b -->\nc\n" leaves
    # an L2 file's :asm body is nasm's
    "a.sl" ":asm t {\n    nop\n}\n;\nword a 0 end\n" "jgcc3jgcc" ":asm t {\n    ; nop\n}\n;\n# word a 0 end\n" leaves
    # none known: said, nothing done
    "a.json" "{\n" "gcc" lev-on out "no comment sign is known for this file (:set cms=SIGN)" assert-contains
    "a.json" "{\n" "gcc" "{\n" leaves
end

test "the sign set: :set cms, a script's comment-sign"
    "a.json" "{\n" ":set cms=//\rgcc" "// {\n" leaves
    "a.sl" "a\n" ":set cms=/*%s*/\rgcc" "/* a */\n" leaves
    "a.sl" "a\n" ":set cms=/*%s*/\r:set cms?\r" lev-on out "commentstring=/*%s*/" assert-contains
    "a.c" "a\n" ":set commentstring\r" lev-on out "commentstring=//" assert-contains
    "a.foo" "a\n" "gcc" "@@ a\n" leaves
    "a.bar" "a\n" "gcc" "<< a >>\n" leaves
end
