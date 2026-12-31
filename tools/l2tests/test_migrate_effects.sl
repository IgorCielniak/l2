# The migration tool's rules effects and types (tools/migrate/effects.sl,
# tools/migrate/types.sl): files written anew and compared with the text expected,
# and what they do compiled.
#
#   tools/l2tests/run.sh tools/l2tests/test_migrate_effects.sl

import ./support.sl

global g_tool       # the tool built by before-all (a path)
global g_tool_n

before-all
    "selfhost/l2s" root-path exists? not if ret end
    "l2migrate" scratch-path g_tool_n! g_tool!
    root "selfhost/l2s" root-path _sup_command "tools/migrate/main.sl" root-path cmd_arg "--no-cache" cmd_arg
    "--temp-dir" cmd_arg "l2migrate-build" scratch-path cmd_arg "-o" cmd_arg g_tool @ g_tool_n @ cmd_arg
    300000 cmd_timeout run code if err fail-test end
end

# The file changed by the rule, with options after it.
[*, text:str, rule:str, options:str | file:str] -> [* | after:str]
word migrated
    let text:str rule:str options:str file:str in
        file text write-scratch 2drop
        scratch g_tool @ g_tool_n @ _sup_command "--rule" cmd_arg rule cmd_arg "--write" cmd_arg
        "--l2s" cmd_arg "selfhost/l2s" root-path cmd_arg options.len if options cmd_arg end file cmd_arg 120000 cmd_timeout run
        file read-scratch
    end
end
[*, text:str | after:str] -> [*]
word effects let text:str after:str in text "effects" "" "p.sl" migrated after assert-str= end end
[*, text:str | after:str] -> [*]
word types let text:str after:str in text "types" "" "p.sl" migrated after assert-str= end end

test "the rule effects: the comment's effect above the word, the rest of it stays"
    "import stdlib.sl

#copy_text [*, dst:ptr, src:ptr | n] -> [* | dst:ptr]
# Copies n bytes.
word copy_text let d s n in n for i in s i + u8@ let b in d i + b u8! end end d end end

#shout [*, text | len:int] -> [*]  with a line end
word shout puts end

#   pair [* | x] -> [*, x | x]   twice.
word pair dup end
word main \"ab\" shout 1 pair 2drop \"x\" drop pair 2drop 0 end
" "import stdlib.sl

# Copies n bytes.
[*, dst:ptr, src:ptr | n:int] -> [* | dst:ptr]
word copy_text let d s n in n for i in s i + u8@ let b in d i + b u8! end end d end end

# with a line end
[*, text:ptr | len:int] -> [*]
word shout puts end

# twice.
[* | a] -> [*, a | a]
word pair dup end
word main \"ab\" shout 1 pair 2drop \"x\" drop pair 2drop 0 end
" effects
end

test "the rule effects: registers, code, the return stack, errors, ways"
    "import stdlib.sl
#add2 [*, a | b] -> [* | sum]
# The sum.
:asm add2 [*, a:rax | b:rbx] -> [* | sum:rax] { add rax, rbx } ;
#each2 [*, n | f:Quot] -> [*]
# Calls f [* | i:int] -> [*] for each.
word each2 let n f in n for i in i f qcall end end end
#opened [* | name:ptr] -> [* | fd:int] || [* | neg_errno:int]
word opened drop -2 end
#maybe [* | n:int] -> [* | n:int] || [*, n:int | more:int]
word maybe dup if 1 end end
#leave [* | code:int] -> (does not return)
word leave exit end
#deeper [* | n:int] -> [* | x]  R: [*, n ... | x] -> [*, n ... | x]
word deeper rpick end
word main 0 end
" "import stdlib.sl
# The sum.
[*, a:any:rax | b:any:rbx] -> [* | sum:any:rax]
:asm add2 { add rax, rbx } ;
# Calls f for each.
[*, n:int | f:(i:int -> )] -> [*]
word each2 let n f in n for i in i f qcall end end end
[* | name:ptr] -> [* | fd:int|Errno]
word opened drop -2 end
[* | n:int] -> [* | n:int] || [*, n:int | more:int]
word maybe dup if 1 end end
[* | code:int] -> [*]
word leave exit end
[* | n:int] -> [* | any]  R: [*, n ... | a] -> [*, n ... | a]
word deeper rpick end
word main 0 end
" effects
end

test "the rule effects: a word without one gets it, not with --only-written; main never"
    "import stdlib.sl\nword shout puts end\n[*, a | b] -> [* | a]\nword keep drop end\nword main \"a\" shout 0 end\n"
    let text:str in
        text "import stdlib.sl\n[*, ptr | int] -> [*]\nword shout puts end\n[*, a | b] -> [* | a]\nword keep drop end\nword main \"a\" shout 0 end\n" effects
        text "effects" "--only-written" "p.sl" migrated text assert-str=
    end
end

test "the rule effects: a name and that with _len are an address and its length"
    "import stdlib.sl\n#held [*, path, path_len | x] -> [* | x]\nword held nip nip end\nword main 0 end\n"
    "import stdlib.sl\n[*, path:ptr, path_len:int | a] -> [* | a]\nword held nip nip end\nword main 0 end\n" effects
end

test "the rule effects: strings and Markdown"
    "import stdlib.sl\nword main \"#f [*, a:ptr | n:int] -> [*]\\nword f puts end\\n\" puts 0 end\n"
    "import stdlib.sl\nword main \"[*, a:ptr | n:int] -> [*]\\nword f puts end\\n\" puts 0 end\n" effects
    # (lines that end in both ways: over as many lines as there are)
    "import stdlib.sl\nword main \"#f [*, a:ptr | n:int] -> [*]\\nword f puts\nend\\n\" puts 0 end\n"
    "import stdlib.sl\nword main \"[*, a:ptr | n:int] -> [*]\nword f puts\nend\n\" puts 0 end\n" effects
    # (the word comes in the next string; and an item on the comment's next line)
    "import stdlib.sl\nword main \"#f [*, a:ptr | n:int] -> [*]\" \"\\nword f puts end\\n\" 2drop puts 0 end\n"
    "import stdlib.sl\nword main \"[*, a:ptr | n:int] -> [*]\" \"\\nword f puts end\\n\" 2drop puts 0 end\n" effects
    "import stdlib.sl\n# Sorts.  cmp [*, a:int |\n# b:int] -> [* | order:int] says which goes first.\n#f [* | cmp:Quot] -> [*]\nword f drop end\nword main 0 end\n"
    "import stdlib.sl\n# Sorts.  cmp says which goes first.\n[* | cmp:(a:int b:int -> order:int)] -> [*]\nword f drop end\nword main 0 end\n" effects
    "# T\n\n| `S.x@` | `[* \\| s:S] -> [* \\| v:int]` |\n" "effects" "" "t.md" migrated
    "# T\n\n| `S.x@` | `[* \\| s:S] -> [* \\| v:int]` |\n" assert-str=
end

test "the rule effects: checkpoints and laws"
    "import stdlib.sl
import lang/law.sl
law [* | s:str] to_upper str_len => str_len
struct S
    field cells Quot*       # [*, sb:ptr, row:int | col:int] -> [* | sb:ptr]
    field undo WordAddr     # [* | s:S] -> [*]: undoes it
end
trusted-law [*, a | b:int] -> [*, b:int | a] swap =>
# `law [* | n:int] neg neg =>` is one.
# The list is left, [*, items:ptr | n].
word f 1 2  #: [*, ptr:ptr, n | x:int]
    2drop
    #: [*]
end
#law [*] -> [*]
word law end
#trusted-law [*] -> [*]
word trusted-law end
#own_law [* | n:int] -> [*]
word own_law drop end
word main f \"`#: [* | b:Fd]` says it.\\n    #area [* | w:int] -> [*]\\n    word area drop end\" 2drop 0 end
"
    "effects" "--only-written" "p.sl" migrated "import stdlib.sl
import lang/law.sl
law [* | s:str] to_upper str_len => str_len
struct S
    field cells (sb:ptr row:int col:int -> sb:ptr)
    field undo ptr(s:S -> )     # undoes it
end
trusted-law [*, a | b:int] -> [*, b:int | a] swap =>
# `law [* | n:int] neg neg =>` is one.
# The list is left, [*, items:ptr | n].
word f 1 2  #: [*, ptr:ptr, n | x:int]
    2drop
    #: [*]
end
[*] -> [*]
word law end
[*] -> [*]
word trusted-law end
[* | n:int] -> [*]
word own_law drop end
word main f \"`#: [* | b:Fd]` says it.\\n    [* | w:int] -> [*]\\n    word area drop end\" 2drop 0 end
" assert-str=
end

test "a word without an effect: the names of its leading let"
    "import stdlib.sl
word twice let n in n 2 * end end
word say let s:str n:int in s puts n puti end end
word two
    # (both)
    let a_ b
        in a_ b + end end
word one 1 + end
word main 0 end
" "import stdlib.sl
[* | n:int] -> [* | int]
word twice let n in n 2 * end end
[*, s:str | n:int] -> [*]
word say let s:str n:int in s puts n puti end end
[*, a:any | b:any] -> [* | any]
word two
    # (both)
    let a_ b
        in a_ b + end end
[* | int] -> [* | int]
word one 1 + end
word main 0 end
" effects
end

test "the rule types"
    "kind Fd int
kind Pair (int byte)      # two
struct S field on flag field to WordAddr field kind int end
# The field each byte shown is in (14 -> 0.3 ns a byte), called as f:(flag -> byte).
[* | ok:flag] -> [* | flag]
word w let ok:flag b:byte in b drop ok as flag end end
word flag? 0 end
[*, flag:ptr | byte:int] -> [*]
word at_once ! end
[*] -> [* | flag:rax]
:asm yes { mov rax, 1 } ;
word main \"word a end\\nkind X int\\nlet a:flag in\" 2drop 0 end
" "type Fd int
type Pair (int int)      # two
struct S field on bool field to ptr(... -> ...) field kind int end
# The field each byte shown is in (14 -> 0.3 ns a byte), called as f:(bool -> int).
[* | ok:bool] -> [* | bool]
word w let ok:bool b:int in b drop ok as bool end end
word flag? 0 end
[*, flag:ptr | byte:int] -> [*]
word at_once ! end
[*] -> [* | bool:rax]
:asm yes { mov rax, 1 } ;
word main \"word a end\\ntype X int\\nlet a:bool in\" 2drop 0 end
" types
end

test "an effect in a string: the string's other escapes stay"
    "import stdlib.sl
word main \":effect [* | x] -> [* | y]\\r\\e\\x41\" 2drop 0 end
" "import stdlib.sl
word main \":effect [* | any] -> [* | y:any]\\r\\e\\x41\" 2drop 0 end
" effects
end

test "the rule effects: a private type is written without its file"
    "import stdlib.sl
private
    struct Node field n int end
    word node Node.size alloc let p:Node in p end end
    word its let p:Node in p Node.n@ end end
end
word main node its drop 0 end
" "import stdlib.sl
private
    struct Node field n int end
    [*] -> [* | Node]
    word node Node.size alloc let p:Node in p end end
    [* | p:Node] -> [* | int]
    word its let p:Node in p Node.n@ end end
end
word main node its drop 0 end
" effects
end
