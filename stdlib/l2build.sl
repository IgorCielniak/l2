# l2build.sl: L2 programs compiled while the program runs, by l2s's library,
# from texts in memory or files, their diagnostics as structs.  For compiles
# by the l2s program (several at once, a cache, a build's steps) see
# build.sl; for text to run in this process, eval.sl.
#
#   l2_build_new
#   let b in
#       b "main.sl" "import util.sl\nword main twelve end" l2_build_source
#       b "util.sl" "word twelve 12 end" l2_build_source
#       b "-o" l2_build_option b "app" l2_build_option
#       b l2_build_run 0 != if
#           b l2_build_diags for i in b i l2_build_diag BuildDiag.message@ dup strlen puts end
#       end
#       b l2_build_free
#   end
#
# These are libs/l2.h's functions of the same names.  They need the library
# with l2s's whole command line: l2s links a program that uses them with
# build/libl2s.so, which it then loads from there; with
# L2S_LIB=build/libl2s-full.a (./build.sh libl2s-full builds it) the program holds
# the library itself (5 MB).
#
# A compile runs in a child process: a crash, an exit or an endless loop in
# its compile-time code is the child's.  Compile-time code still runs with
# this program's rights.  One compile at a time: l2_build_run waits for it,
# and evals and builds of other threads wait too.

import core.sl

# A diagnostic.  Its strings are C strings that stay until the build's next
# run or its end.
struct BuildDiag
    field severity ptr      # "error", "warning", ...
    field code ptr          # "" when it has none
    field message ptr
    field path ptr          # 0: of no place
    field json ptr          # all of it, a line of JSON
    field line int          # from 1
    field column int
    field length int
end

#l2_build_new [*] -> [* | own b:ptr]
# A build of nothing yet; l2_build_free lets it go.
:asm l2_build_new {
extern l2s_build
    xor eax, eax
    call l2s_build
    sub r12, 8
    mov [r12], rax
}
;

#l2_build_option [*, b:ptr, s:ptr | n:int] -> [*]
# One argument of l2s's command line (-o and its value are two).
:asm l2_build_option {
extern l2s_build
    mov eax, 1
    call l2s_build
    add r12, 24
}
;

#l2_build_source [*, b:ptr, name:ptr, name_n:int, text:ptr | text_n:int] -> [*]
# A source: the first is the program, the others are read in place of the
# files of their names (a relative name is one in the current directory).
# The text is copied; text 0: the file itself.
:asm l2_build_source {
extern l2s_build
    mov eax, 2
    call l2s_build
    add r12, 40
}
;

#l2_build_timeout [*, b:ptr | ms:int] -> [*]
# A run that takes longer is killed (0: none is).
:asm l2_build_timeout {
extern l2s_build
    mov eax, 3
    call l2s_build
    add r12, 16
}
;

#l2_build_run [* | b:ptr] -> [* | status:int]
# Compiles: l2s's exit status (0: no error), 128 and the signal's number when
# it crashed, -1 when it could not be started, -2 when its time was up.
:asm l2_build_run {
extern l2s_build
    mov eax, 4
    call l2s_build
    mov [r12], rax
}
;

#l2_build_diags [* | b:ptr] -> [* | n:int]
# How many diagnostics the last run gave.
:asm l2_build_diags {
extern l2s_build
    mov eax, 5
    call l2s_build
    mov [r12], rax
}
;

#l2_build_diag [*, b:ptr | i:int] -> [* | d:BuildDiag]
# The diagnostic of that number, from 0 (0: there is none).
:asm l2_build_diag {
extern l2s_build
    sub r12, 8
    mov qword [r12], 0
    mov eax, 6
    call l2s_build
    add r12, 16
    mov [r12], rax
}
;

#l2_build_output [* | b:ptr] -> [*, tmp addr:ptr | n:int]
# What else the last run wrote (output of compile-time code, the assembly
# with --emit-asm -o -), there until the next run.
:asm l2_build_output {
extern l2s_build
    ; (its length is written on the native stack)
    push 0
    sub r12, 8
    mov [r12], rsp
    mov eax, 7
    call l2s_build
    pop rcx
    mov [r12 + 8], rax
    mov [r12], rcx
}
;

#l2_build_free [* | b:ptr] -> [*]
# The build and its diagnostics go (0 is fine).
:asm l2_build_free {
extern l2s_build
    mov eax, 8
    call l2s_build
    add r12, 8
}
;
