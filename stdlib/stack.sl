# stack - stacks of your own beside the data stack
#
#   import stack.sl
#
#   stack points 64                 # room for 64 cells
#   stack open_files:Fd 16          # for 16 cells of kind Fd
#
#   7 >points  8 >points            # puts 7, then 8 on it
#   points@ puti                    # 8: the one on top, which stays there
#   points> points> + puti          # 15: takes them off
#   points.depth puti               # 0
#
# `stack NAME N` and `stack NAME:KIND N`, at the top level, define a stack of N
# cells (a number or a const) and its words:
#   >NAME       [* | any] -> [*]            puts x on it
#   NAME>       [*] -> [* | any]            takes the top one off
#   NAME@       [*] -> [* | any]            the top one, left there
#   NAME.depth  [*] -> [* | n:int]        how many are on it
#   NAME.clear  [*] -> [*]                takes them all off
#   NAME.data   [*] -> [* | cells:ptr]    where its cells are, the bottom one first
#
# With a kind the x are of it, and the compiler warns of another.  KIND is one
# of one cell: of a struct it is the address, not a copy.
#
# The words are a few instructions where they stand, and look at no limit: more
# than N on it writes over other data, and taking from an empty one gives a
# cell that is not its own.  A program built with --debug, --check-dstack,
# --check-memory or `-D L2_CHECK_STACKS` checks each: it ends there (SIGABRT,
# status 134) with
#   error: the stack points is full (size 64) at >points
#   error: the stack points is empty at points>
# (--debug: "in word WORD" after it), and so does code in the REPL and in an eval.
#
# A stack is one for the whole program, as a `global` is: threads that use the
# same one need a mutex round it (threads.sl), or a stack each.  Tasks of
# async.sl and generators share it too: what one leaves there across an await
# or a yield, another finds on top.

import stdlib.sl
import lang/gvars.sl
import lang/short_circuit.sl

# An error at the token.
[*, message:any | token:any] -> [*]
word __st-fail
    let msg tok in
        "error" "stack-invalid" "ct_diagnostic" nil msg tok token-origin list-new diagnostic-new ct-diagnostic-raise
    end
end
compile-only

# The strings from the nil on, joined.
[*, nil:any, parts ... | last:any] -> [* | text:any]
word __st-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

# A name as its file has it: the compiler puts FILE: before a private one.
[* | name:a] -> [* | name:a]
word __st-shown ":" string-split list-last end
compile-only

# Identifiers with a dot between them: ALIAS.NAME.
[* | name:any] -> [* | bool]
word __st-name?
    "." string-split let parts in
        parts list-length for i in parts i list-get identifier? not if 0 ret end end
    end
    1
end
compile-only

# A stack's NAME or NAME:KIND: what the compiler puts before a private name
# (FILE:, else ""), its name and its kind (nil: none), name nil when it is
# neither.
[* | token:any] -> [*, file:any, name:any | kind:any]
word __st-parts
    let tok in
        tok token-lexeme ":" string-split "" let parts file in
            # (FILE is the file's name, ALIAS. before it and ~2, ~3 after it)
            parts list-length 1 > and-if
                parts 0 list-get "~" string-split 0 list-get tok token-origin source-origin-path "/" string-split list-last string-ends-with?
            end if
                parts 0 list-get ":" string-append file! parts 1 parts list-length list-slice parts!
            end
            file
            parts list-length 2 > if nil elif parts 0 list-get dup __st-name? not if drop nil end
            parts list-length 1 > if parts 1 list-get else nil end
        end
    end
end
compile-only

# The words check the stack's limits: see the top.
[*] -> [* | bool]
word __st-checked?
ifdef L2_DEBUG_NAMES
    1
elsedef
ifdef __L2_CHECK_MEMORY
    1
elsedef
ifdef __L2_CHECK_DSTACK
    1
elsedef
ifdef L2_CHECK_STACKS
    1
elsedef
    ct-program-events? not
endif
endif
endif
endif
end
compile-only

ifdef L2_DEBUG_NAMES
# With --debug: the name of the word that used the stack's word whose check
# failed (len 0: not known).
[*] -> [*, addr:ptr:rsi | len:int:rdx]
:asm __st_user {
    mov r8, [rsp + 24]          ; past __st_end, _stack_full and the stack's word
    dec r8
    call __l2_crash_word
}
;
endif

# Ends the program after the message, with the word that did it when known.
[*] -> [*]
word __st_end
ifdef L2_DEBUG_NAMES
    # (compile-time code has no such names)
    CT not if __st_user else "" end
    dup if " in word " ewrite_buf ewrite_buf else 2drop end
endif
    ecr
    syscall.getpid 6 syscall.kill drop
    134 exit
end
noreturn
noinline

# Ends the program: the stack named so has no room for one more.
[*, addr:ptr, len:int | size:int] -> [*]
word _stack_full
    let name:str size in
        "error: the stack " ewrite_buf name ewrite_buf " is full (size " ewrite_buf size uint>str ewrite_buf
        ") at >" ewrite_buf name ewrite_buf
    end
    __st_end
end
noreturn
noinline

# Ends the program: nothing is on the stack named so for the word.
[*, addr:ptr, len:int, word:ptr | word_len:int] -> [*]
word _stack_empty
    "error: the stack " ewrite_buf 2swap ewrite_buf " is empty at " ewrite_buf ewrite_buf
    __st_end
end
noreturn
noinline

# A stack's size: a number, or a const that is one.
[* | token:any] -> [* | n:int]
word __st-number
    let tok in
        tok token-lexeme 0 let s steps in
            begin
                s try-string>int if ret end drop
                s ct-def-find dup nil? not if ct-def-source end dup nil? if drop break end
                " " string-split let ps in
                    ps 0 list-get "const" string-equal? steps 32 < and not if break end
                    ps list-last string-strip s!
                end
                1 steps+!
            again
        end
        nil "a stack's size is a number of cells or a const, not '" tok token-lexeme "'" __st-join tok __st-fail
        0
    end
end
compile-only

# The token of the stack's word, given its effect and description.
[*, name:any, word:any, effect:any | doc:any] -> [* | token:any]
word __st-word
    let name w effect doc in
        w effect ct-def-set-kinds drop
        w doc ct-def-set-doc
        name w token-with-lexeme
    end
end
compile-only

# The words of the stack n (name its token), its cells of the kind (nil: any).
[*, name:any, n:int, kind:any | size:any] -> [*]
word __st-define
    let name n kind size in
        # (its count of cells, then the cells)
        n gvars-label 0 -7 string-slice "_stack" string-append size int>string let label cells in
            nil "alignb 8\n" label ": resq " size 1 + int>string "\n" __st-join ct-output-append-bss
            "x:" kind nil? if "any" else kind end string-append
            let x in
                name nil ">" n __st-join nil "[* | " x "] -> [*]" __st-join nil "Puts x on the stack " n " (" cells " cells)." __st-join __st-word
                name nil n ">" __st-join nil "[*] -> [* | " x "]" __st-join nil "Takes the top one off the stack " n "." __st-join __st-word
                name nil n "@" __st-join nil "[*] -> [* | " x "]" __st-join nil "The top one of the stack " n ", left there." __st-join __st-word
                name nil n ".depth" __st-join "[*] -> [* | n:int]" nil "How many cells are on the stack " n "." __st-join __st-word
                name nil n ".clear" __st-join "[*] -> [*]" nil "Takes all off the stack " n "." __st-join __st-word
                name nil n ".data" __st-join "[*] -> [* | cells:ptr]" nil "Where the cells of the stack " n " are, the bottom one first." __st-join __st-word
            end
            name label token-with-lexeme
            let push pop top depth clear data at in
                `[*] -> [* | n:int:rax]
                :asm $(depth) { mov rax, [rel $(at)] } ;
                [*] -> [*]
                :asm $(clear) { mov qword [rel $(at)], 0 } ;
                [*] -> [* | cells:ptr:rax]
                :asm $(data) { lea rax, [rel $(at) + 8] } ;`
                __st-checked? if
                    push nil n ".put_unchecked" __st-join token-with-lexeme pop nil n ".take_unchecked" __st-join token-with-lexeme top nil n ".top_unchecked" __st-join token-with-lexeme
                else push pop top end
                let put take look in
                    `[* | any:rax] -> [*]
                    :asm $(put) {
                        lea rdx, [rel $(at)]
                        mov rcx, [rdx]
                        mov [rdx + rcx * 8 + 8], rax
                        inc rcx
                        mov [rdx], rcx
                    } ;
                    [*] -> [* | any:rax]
                    :asm $(take) {
                        lea rdx, [rel $(at)]
                        mov rcx, [rdx]
                        mov rax, [rdx + rcx * 8]
                        dec rcx
                        mov [rdx], rcx
                    } ;
                    [*] -> [* | any:rax]
                    :asm $(look) {
                        lea rdx, [rel $(at)]
                        mov rcx, [rdx]
                        mov rax, [rdx + rcx * 8]
                    } ;`
                    syntax-concat
                    __st-checked? if
                        name nil "\"" n __st-shown "\"" __st-join token-with-lexeme name cells token-with-lexeme
                        name nil "\"" n __st-shown ">\"" __st-join token-with-lexeme name nil "\"" n __st-shown "@\"" __st-join token-with-lexeme
                        let text limit taking looking in
                            `[* | any] -> [*]
                            word $(push) $(depth) $(limit) >= if $(text) $(limit) _stack_full end $(put) end
                            [*] -> [* | any]
                            word $(pop) $(depth) 0 == if $(text) $(taking) _stack_empty end $(take) end
                            [*] -> [* | any]
                            word $(top) $(depth) 0 == if $(text) $(looking) _stack_empty end $(look) end`
                        end
                        syntax-concat
                    end
                    emit
                end
            end
        end
    end
end
compile-only

# stack NAME N, stack NAME:KIND N: see the top.
[*] -> [*]
word stack
    ct-parser-current "stack needs a name and a number of cells: stack points 64" let at usage in
        ct-parser-definition nil? not if
            nil "stack stands at the top level, not in the definition of '" ct-parser-definition "'" __st-join at __st-fail
        end
        2 for i in
            i ct-parser-peek dup nil? if drop 1 else token-line at token-line == not end if usage at __st-fail end
        end
        ct-parser-consume ct-parser-consume let name number in
            name __st-parts let file own kind in
                own nil? if
                    nil "a stack's name is NAME or NAME:KIND, not '" name token-lexeme "'" __st-join name __st-fail
                end
                file own string-append let n in
                    kind nil? not if
                        kind ct-kind-info let k in
                            k nil? if nil "stack " n ": there is no type '" kind "' before it" __st-join name __st-fail end
                            k "cells" map-get drop 1 == not if
                                nil "stack " n ": a kind of one cell, and " kind " is " k "cells" map-get drop int>string __st-join name __st-fail
                            end
                        end
                    end
                    # (>r, a stack of another file; the REPL may define one again)
                    ct-program-events? if
                        nil ">" n __st-join nil n ">" __st-join nil n "@" __st-join list-new swap list-append swap list-append swap list-append let ws in
                            ws list-length for k in
                                ws k list-get ct-def-exists? if
                                    nil "stack " n ": there is a word " ws k list-get " already" __st-join name __st-fail
                                end
                            end
                        end
                    end
                    number __st-number let size in
                        size 1 < size 0x10000000 > or if
                            nil "stack " n ": from 1 to 268435456 cells, not " size int>string __st-join number __st-fail
                        end
                        name n kind size __st-define
                    end
                end
            end
        end
    end
end
immediate
compile-only

# `stack` defines the name after it, and words of it.
[*] -> [*]
word __st-forms "stack NAME:KIND >NAME NAME> NAME@" ct-parser-register-definition-form end
compile-only
compile-time __st-forms
