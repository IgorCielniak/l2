# l2s: a compiler of a subset of L2, written in that subset; it compiles
# itself.  It reads a program (the file named, or stdin) and writes NASM
# x86-64 assembly on stdout:
#
#     l2s [-I DIR] [-D NAME] prog.sl > prog.asm
#     nasm -f elf64 prog.asm -o prog.o && ld prog.o -o prog
#
# The subset:
#
#   word NAME ... end           a word; words may call words defined later
#   :asm NAME { ... } ;         a word of assembly, its body copied as it is
#   import PATH                 a file, once (next to the importing file, as
#                               the path says, in stdlib/, in the -I
#                               directories, next to l2s and in its stdlib/)
#   import PATH as P            its names as P.NAME
#   cimport "H.h" [as P]        a C header, through the C preprocessor: its
#                               functions, structs, unions, enum constants
#                               and integer #defines, as l2c reads them
#   const NAME VALUE            NAME stands for the token VALUE
#   macro NAME (P ...) `...` emit ;
#                               a macro of a quotation: $P in it stands
#                               for the argument (a token or a quotation)
#   macro NAME (P ...) CODE ;   a macro of code, run in the compiler (see
#                               Compile-time code), as are the words marked
#   immediate, compile-only     immediate (run where the parser meets them)
#                               or compile-only, $( CODE ) in a quotation
#   compile-time NAME           and compile-time; they have l2c's built-ins
#                               for integers, strings, lists, maps, tokens,
#                               Syntax, source cursors, emit, the parser and
#                               the output's data and bss, and match tests
#                               the input that follows
#   inline word NAME ... end    a word whose body is compiled where it is
#                               called
#   inline :asm NAME { ... } ;  an :asm word copied where it is called
#   preserve, noinline          taken and ignored (every word is emitted,
#                               and only inline words are copied)
#   priority N                  the next definition's priority: as in l2c,
#                               a name's definition of the highest priority
#                               is the one used, the newest on a tie, seen
#                               from its end on (also by calls before it)
#   extern ...                  a C function (see C functions), structs
#                               passed and returned by value
#   callback RET NAME(...)      NAME.cb: a C function running the word
#   struct, cstruct, cunion     layouts and the words for their fields
#   if ... else ... end         an if on the line of an else continues its
#                               chain, which one end closes; l2c's rules
#                               for more or fewer ends than blocks
#   while ... do ... end, N for ... end (r@ the count, N down to 1),
#   begin ... again, break, continue, ret, label NAME, goto NAME
#   with A B ... in ... end     locals: a name pushes its cell's address
#   match [PATTERN] => ... end  integers, characters, consts, strings,
#                               ranges, alternatives, *, _, when guards
#   [ ... ]  { 1 2 }:N          lists: captured cells, or literals in .bss
#   &NAME                       the address of a word (for call)
#   42 -7 0xff 0b101 0o17 1_000 integers
#   1.5 -2.5e-3 .5              floats (their bits; correctly rounded)
#   'a' '\n' '\x41'             characters
#   "text\n"                    strings: their address, then their length
#   here, CT                    the place as a string; 0
#   ifdef, ifndef, elsedef, endif, define, flags "-I DIR -D NAME" (and
#                               -I, -D on l2s's command line)
#   # ...                       comments
#
# A program defines its primitives as :asm words: prims.sl has the
# stdlib's basic ones, and l2s compiles the stdlib's stdlib.sl (with its
# imports) too.  syscall is built in, as in l2c, and an :asm _start
# replaces the start l2s writes.  `main` runs first; the value it leaves on
# the stack, if any, is the exit code.  The code keeps l2c's conventions:
# the data stack in r12, the return stack in r13, a with block's frame on
# the return stack and in rbp, and sys_argc and sys_argv set before main.
# A small :asm word defined before a call is copied there (as l2c does: up
# to 8 lines, no labels, no rsp), and a push of a value followed by a pop
# of it is left out.

import prims.sl

# ---- Memory ----------------------------------------------------------------
#
# 1 GiB at a fixed address (0x20000000), given pages as they are used:
# the variables (a cell each) first, then the tables and buffers, each at
# its MiB, and compile-time code's memory from 0x40000000.

const base 0x20000000
const heap_size 0x40000000

word heap-init
    # (shared through a memfd, for the helper calling C functions at
    # compile time; private when it cannot be)
    # (mem-fd, 0x200005c0, is in that memory)
    argv @ 1 2 319 syscall
    with fd in
        fd @ 0 >= if
            fd @ 0x51000000 2 77 syscall 0 == if
                base heap_size 3 0x100001 fd @ 0 sys-mmap base == if
                    0x200005c0 fd @ ! ret
                end
            end
            fd @ 1 3 syscall drop
        end
    end
    base heap_size 3 0x104022 -1 0 sys-mmap
    base != if
        2 "l2s: cannot map memory\n" sys-write drop
        1 exit
    end
    0x200005c0 -1 !
end

inline word cur 0x20000000 end          # the next byte of the source
inline word src-end 0x20000008 end      # the end of the current file's text
inline word lineno 0x20000010 end       # the line cur is on
inline word file 0x20000018 end         # the current file's entry
inline word tok 0x20000020 end          # the token: its address and length
inline word tok-len 0x20000028 end
inline word tok-line 0x20000030 end
inline word labels 0x20000038 end       # labels made so far
inline word nwords 0x20000040 end       # the counts of the tables' entries
inline word nrefs 0x20000048 end
inline word nlocals 0x20000050 end
inline word nstrings 0x20000058 end
inline word nfiles 0x20000060 end
inline word wdepth 0x20000068 end       # the with frames open in the word
inline word brk 0x20000070 end          # the innermost loop's labels (-1: none)
inline word cont 0x20000078 end
inline word loop-depth 0x20000080 end   # wdepth at the innermost loop
inline word src-free 0x20000088 end     # where the next file's text goes
inline word pool-free 0x20000090 end    # where the next string's bytes go
inline word obuf 0x20000098 end         # the output: its buffer and length
inline word on 0x200000a0 end
inline word pushed 0x200000a8 end       # the output's length after the last push
inline word push-at 0x200000b0 end      # and before it
inline word floor 0x200000b8 end        # the first local the code sees
inline word wordno 0x200000c0 end       # the word being compiled
inline word mdepth 0x200000c8 end       # macro expansions being read
inline word mfloor 0x200000d0 end       # the first of them the file reads
inline word last-on 0x200000d8 end      # the output's length before the last
                                        # word, its refs and its entry (0: the
                                        # last definition was no word)
inline word last-nrefs 0x200000e0 end
inline word last-entry 0x200000e8 end
inline word force-inline 0x200000f0 end # an inline :asm being read
inline word chain-line 0x200000f8 end   # the line of the else whose block is
                                        # compiled (-1: in no else's block)
inline word chain-close 0x20000100 end  # an if of an else-chain just ended
inline word own-start 0x20000108 end    # the program has its own :asm _start
inline word prio 0x20000110 end         # the priority given to the next
inline word prio-set 0x20000118 end     # definition, and whether one was
inline word lit-at 0x20000120 end       # the last integer pushed: the output's
inline word lit-end 0x20000128 end      # length before and after it, and its
inline word lit-val 0x20000130 end      # value
inline word nincs 0x20000138 end        # the -I directories given by flags
inline word nctypes 0x20000140 end      # the cstructs and cunions
inline word struct-name 0x20000148 end  # the struct being read: its name
inline word nbss 0x20000158 end         # the { } lists
inline word ndefs 0x20000160 end        # the names define gave
inline word defining 0x20000168 end     # the inline word being defined (0: none)
inline word ctl-n 0x20000170 end        # the blocks open (see Blocks)
inline word ctl-base 0x20000178 end     # the first of them the code sees
inline word pending 0x20000180 end      # blocks more an end closes
inline word ct-target 0x20000380 end    # where compile-time code's operations
                                        # go (0 the program, 1 the code being
                                        # compiled; see Control frames)
inline word cgf-n 0x20000388 end        # its frames in the code being compiled,
inline word cgf-floor 0x20000390 end    # the first of the body's,
inline word cg-loopf 0x20000398 end     # the first inside its innermost loop
inline word loop-ctl 0x200003a0 end     # the block of the innermost loop
inline word blk-type 0x200003a8 end     # the next block's type (see ctl-type-name)
inline word cg-nlab 0x200003b0 end      # labels of compile-time code being
inline word cg-labfloor 0x200003b8 end  # compiled, and the operations going
inline word cg-nlfix 0x200003c0 end     # to them
inline word cg-lfixfloor 0x200003c8 end
inline word rw-epoch 0x200003d0 end     # rewrites (see Rewrites): the rules'
inline word rw-nrules 0x200003d8 end    # changes, each stage's rules (2 cells),
inline word rw-next 0x200003e8 end      # the last id, the names made,
inline word rw-gen 0x200003f0 end
inline word rw-pipes 0x200003f8 end     # each stage's active pipelines (2 cells),
inline word rw-max 0x20000408 end       # the step budget,
inline word rw-loopdet 0x20000410 end   # loop detection on,
inline word rw-ready 0x20000418 end     # set up,
inline word rw-count 0x20000420 end     # the steps taken,
inline word rw-ncap 0x20000428 end      # the captures of a match,
inline word tw-n 0x20000430 end         # the tokens read ahead, whether the
inline word tw-eof 0x20000438 end       # input ended,
inline word rw-off 0x20000440 end       # a body read without rewrites,
inline word rw-scope 0x20000448 end     # the pipelines saved,
inline word rw-total 0x20000450 end     # the rules,
inline word rw-scanning 0x20000458 end  # a body searched for a match,
inline word cp-var 0x20000460 end       # a capture's parts,
inline word cp-name 0x20000468 end
inline word cp-cons 0x20000470 end
inline word rw-sim 0x20000478 end       # rewrites run on a list: the list,
inline word rw-slist 0x20000480 end     # the place, the steps, their budget,
inline word rw-spos 0x20000488 end      # the patches
inline word rw-scount 0x20000490 end
inline word rw-slimit 0x20000498 end
inline word rw-spatches 0x200004a0 end
inline word emit-direct 0x200004a8 end  # compile-time code runs for compile-time
inline word next-direct 0x200004b0 end  # (see flush-direct)
inline word exp-limit 0x200004b8 end    # ct-expansion-set-depth-limit's (0: 256)
inline word lp-n 0x200004c0 end         # language packs (see Language packs),
inline word hk-n 0x200004c8 end         # token hooks, the last hook's id,
inline word hk-next 0x200004d0 end
inline word hk-sp 0x200004d8 end        # the hooks being run,
inline word tok-hook 0x200004e0 end     # ct-parser-set-token-hook's word (0: none)
inline word ct-calls 0x200004e8 end     # compile-time words running, nested
inline word lab-n 0x200004f0 end        # the definition's labels and gotos
inline word lab-floor 0x200004f8 end    # (from lab-floor on), and an inline
inline word lab-x 0x20000500 end        # word's expansion's number (0: none)
inline word lst-n 0x20000508 end        # list literals open: their blocks' depth
inline word ct-pre-n 0x20000510 end     # the text preamble compile-time code made
inline word bss-set 0x20000518 end      # its bss replaces the runtime's
inline word asm-ready 0x20000520 end    # :asm words at compile time: the
inline word code-next 0x20000528 end    # memory mapped, the next byte of
inline word data-next 0x20000530 end    # their code and of their data, the
inline word data-done 0x20000538 end    # output's data and bss placed there,
inline word bss-done 0x20000540 end     # the output's replacements made and
inline word out-gen 0x20000548 end      # their count when it was placed, the
inline word placed-gen 0x20000550 end   # labels placed (name, address) and
inline word nsyms 0x20000558 end        # the code made (entry, address)
inline word njit 0x20000560 end
inline word fault-word 0x20000568 end   # the word a fault runs (fault-entry)
inline word nsubs 0x20000570 end        # events: the subscriptions, the last
inline word sub-id 0x20000578 end       # one's number, events turned off
inline word events-off 0x20000580 end
inline word out-fd 0x20000588 end       # where the assembly is written
inline word tok-count 0x20000590 end    # the tokens read (the parser's
inline word at-end 0x20000598 end       # position), injecting at the input's
inline word tail-n 0x200005a0 end       # end, and the text injected there
inline word rng-index 0x200005a8 end    # ct-rng-*: the state's next number,
inline word rng-ready 0x200005b0 end    # seeded
inline word nalias 0x200005b8 end       # names given to definitions' labels
inline word mem-fd 0x200005c0 end       # the memfd of l2s's memory (-1:
inline word helper-in 0x200005c8 end    # private), the helper's replies and
inline word helper-out 0x200005d0 end   # requests (see extern-run)
inline word rec-limit 0x200005d8 end    # the retry limit of error recovery
inline word rec-chain 0x200005e0 end    # the stage of a chain of attempts
inline word rec-attempt 0x200005e8 end  # (0: none), its attempt and limit
inline word rec-chain-limit 0x200005f0 end
inline word rec-active 0x200005f8 end   # the stage of the error being
inline word rec-resume 0x20000600 end   # dispatched (0: none), whether a
inline word rec-point 0x20000608 end    # handler resumed, the point chosen
inline word npoints 0x20000610 end      # restore points made, the last id
inline word rec-next 0x20000618 end
inline word diag-list 0x20000620 end    # the warnings and notes raised
inline word neffs 0x20000628 end        # stack effects declared (see effs)
inline word nposs 0x20000630 end        # reader states kept (see poss)
inline word nctx 0x20000638 end         # macros running (see macro-ctx)
inline word nsess 0x20000640 end        # parser sessions open, and the last
inline word sess-counter 0x20000648 end # id given
inline word nseps 0x20000650 end        # separators set (-1: the default)
inline word opt-rs 0x20000658 end       # --check-rstack, --check-dstack,
inline word opt-ds 0x20000660 end       # --stack-guard, --crash-handler,
inline word opt-sg 0x20000668 end       # --source-embed, --word-table
inline word opt-ch 0x20000670 end
inline word opt-se 0x20000678 end
inline word opt-wt 0x20000680 end
inline word rs-on 0x20000688 end        # the word being compiled checks its
inline word ds-on 0x20000690 end        # return stack, its data stack (and
inline word rs-lab 0x20000698 end       # the labels of the failures)
inline word ds-lab 0x200006a0 end
inline word rs-used 0x200006a8 end      # a return stack check written
inline word kw-addr 0x200006b0 end      # where the word's name is
inline word opt-lib 0x200006b8 end      # a library (--artifact), --c-abi,
inline word opt-cabi 0x200006c0 end     # -o's path
inline word out-path 0x200006c8 end
inline word hdr-names 0x200006d0 end    # the C wrappers' names (address,
inline word hdr-n 0x200006d8 end        # length), for the header
inline word pres 0x200006e0 end         # inline preserve read
inline word opt-noart 0x200006e8 end    # --no-artifact: no output
inline word opt-ctdepth 0x20000a00 end  # --ct-max-depth (0: 1000)
inline word opt-dsz 0x20000a08 end      # --stack-size, --rstack-size (0: 8 MiB)
inline word opt-rsz 0x20000a10 end
inline word opt-strip 0x20000a18 end    # --strip, --small: ld -s
inline word opt-tokens 0x20000a30 end   # --emit-tokens
inline word opt-dfmt 0x20000a48 end     # --diagnostics-format: 0 text, 1 json, 2 sarif
inline word take-a 0x20000a20 end       # an option waiting for its value
inline word take-n 0x20000a28 end
inline word opt-ctmain 0x200006f0 end   # --ct-run-main
inline word opt-leak 0x200006f8 end      # --leak-check, and its ledgers
inline word lk-mem 0x20000700 end        # (see lk-run)
inline word lk-regs 0x20000708 end      
inline word lk-scan 0x20000710 end      
inline word lk-rng 0x20000718 end       
inline word lk-nrng 0x20000720 end      
inline word lk-file 0x20000728 end      
inline word lk-mreg 0x20000730 end      
inline word lk-nmreg 0x20000738 end     
inline word lk-fds 0x20000740 end       
inline word lk-nfds 0x20000748 end      
inline word lk-inh 0x20000750 end       
inline word lk-ninh 0x20000758 end      
inline word lk-man 0x20000760 end       
inline word lk-nman 0x20000768 end      
inline word lk-fan 0x20000770 end       
inline word lk-nfan 0x20000778 end      
inline word lk-cnt 0x20000780 end       
inline word lk-fn 0x20000788 end        
inline word lk-fnn 0x20000790 end       
inline word lk-grp 0x20000798 end       
inline word lk-ngrp 0x200007a0 end      
inline word lk-fdmode 0x200007a8 end
inline word opt-asm 0x200007b0 end      # --emit-asm: the assembly written
inline word opt-run 0x200007b8 end      # --run: the program run once built
inline word art-kind 0x200007c0 end     # 0 exe, 1 shared, 2 static, 3 obj
inline word run-from 0x200007c8 end     # the argument after --, or 0
inline word in-path 0x200007d0 end      # the input file's path, or 0
inline word asm-out 0x200007d8 end      # the assembly goes to stdout    
inline word last-merged 0x20000188 end  # the last block closed was an if
                                        # merged into an else-chain
inline word regular 0x20000190 end      # the definition has an end for each
                                        # block (end-rules change nothing; -1:
                                        # not known yet)
inline word def-cur 0x20000198 end      # where the definition's body starts:
inline word def-end 0x200001a0 end      # the input, its end, line and depth
inline word def-line 0x200001a8 end
inline word def-depth 0x200001b0 end
inline word alias 0x200001b8 end        # the prefix of the import being read
inline word alias-len 0x200001c0 end    # (0: none)
inline word nanames 0x200001c8 end      # the names an aliased file defines
inline word cs-free 0x200001d0 end      # cimport: the scratch's next byte,
inline word co-free 0x200001d8 end      # the declarations' next byte,
inline word ntdefs 0x200001e0 end       # the counts of its maps and tables
inline word ncenv 0x200001e8 end
inline word ncknown 0x200001f0 end
inline word ncemitted 0x200001f8 end
inline word ndnames 0x20000200 end
inline word nctoks 0x20000208 end
inline word cpos 0x20000210 end         # a constant expression's next token
inline word cfail 0x20000218 end        # and whether it failed
inline word cunit-size 0x20000220 end   # a struct's run of bit-fields: the
inline word cunit-bits 0x20000228 end   # unit's size and bits taken, and
inline word cbits-no 0x20000230 end     # the number of the next _bitsN
inline word struct-name-len 0x20000150 end

# The dictionary, of 128-byte entries (see Words), and tables of 64-byte
# entries.
inline word dict 0x20400000 end
inline word buckets 0x3c400000 end      # the dictionary's hash chains
inline word refs 0x20800000 end         # name, length, file, line: a word used before
                                        # its definition
inline word locals 0x20c00000 end       # name, length, depth, slot
inline word strings 0x21000000 end      # address, length
inline word files 0x21400000 end        # path, length, device, inode, the text's
                                        # end and start, the alias (address,
                                        # length)
inline word pool 0x22000000 end         # strings' bytes and paths
inline word srcbuf 0x24000000 end       # the files' text
inline word code 0x2c000000 end         # the output
inline word errbuf 0x3c000000 end       # an error message
inline word statbuf 0x3c100000 end      # a file's stat
inline word ctypes 0x3c800000 end       # cstructs: name, length, size, alignment,
                                        # their C classes (see eightbytes)
inline word defs 0x3ca00000 end         # names given by define: name, length
inline word conds 0x3cb00000 end        # the open ifdefs: whether each is active
inline word ctl 0x3cc00000 end          # the blocks open: kind, merged
inline word ctl-fr 0x56100000 end       # and of each: compile-time code's frame
                                        # (0: the compiler's block), type, line
                                        # given, line, with frames, column
inline word cgf 0x56200000 end          # frames in compile-time code: map, matches
inline word cg-labs 0x56300000 end      # labels: name, operation (-1: not placed)
inline word cg-lfix 0x56400000 end      # operations going to labels: index, label
inline word rw-rules 0x56500000 end     # rewrite rules, each stage's
inline word rw-caps 0x56600000 end      # a match's captures: name, sequence?, start, count
inline word tw 0x57000000 end           # tokens read ahead for rewrites
inline word lp-tab 0x56700000 end       # language packs (48 bytes each)
inline word hk-tab 0x56780000 end       # token hooks (48 bytes each)
inline word hk-run 0x567c0000 end       # the hooks being run, in order
inline word own-tab 0x56800000 end      # each definition's pack, 0 or -1
inline word labs 0x56a00000 end         # label or goto, name, length, line
inline word lsts 0x56a80000 end         # (see lst-n)
inline word ct-pre 0x56b00000 end       # (see ct-pre-n)
inline word asm-syms 0x56b80000 end     # (see nsyms)
inline word asm-jit 0x56bc0000 end      # (see njit)
inline word asm-scr 0x56c00000 end      # a call's cells, a batch's labels
inline word asm-cmd 0x56c80000 end      # a command and its arguments
inline word fault-stack 0x56d00000 end  # the stack a fault is handled on
inline word tail 0x56d20000 end         # (see tail-n)
inline word mt-state 0x56f00000 end     # (see rng-index)
inline word aliases 0x56f10000 end      # (see nalias): name, entry
inline word cap-buf 0x56f20000 end      # an extern's call, as text
inline word helper-io 0x56f30000 end    # a request to the helper
inline word rpoints 0x56f40000 end      # the last 64 restore points
inline word effs 0x56f50000 end         # stack effects declared
inline word poss 0x56f60000 end         # the last 256 reader states kept
inline word macro-ctx 0x56f70000 end    # the macros running (maps)
inline word sessions 0x56f80000 end     # the parser sessions open
inline word seps 0x56f90000 end         # the separators, as set, and
inline word sep-order 0x56fa0000 end    # longest first
inline word for-counts 0x56fb0000 end   # the count a compile-time for began
                                        # with (plus 1; 0: another cell), a
                                        # cell for each two of ct-rstack's
inline word subs 0x56d10000 end         # (see nsubs): number, pattern,
                                        # handler, removed
inline word marks 0x3cd00000 end        # free-ends' else lines, by depth
inline word anames 0x3ce00000 end       # name, length, whether a struct's
inline word cs-base 0x3d000000 end      # cimport: the scratch,
inline word co-base 0x3f000000 end      # the declarations,
inline word tdefs 0x3f800000 end        # the typedefs (name, type),
inline word cenv 0x3f900000 end         # the constants' values,
inline word cknown 0x3fa00000 end       # the structs by tag and name,
inline word cemitted 0x3fb00000 end     # the consts written,
inline word dnames 0x3fc00000 end       # the #defines in order,
inline word ctoks 0x3fd00000 end        # an expression's tokens,
inline word cwords 0x3fe00000 end       # a string's words,
inline word cparts 0x3fe80000 end       # a list's parts,
inline word cdecls 0x3ff00000 end       # a declaration's declarators
inline word cdecls2 0x3ff80000 end
inline word big-m 0x3cf00000 end        # big integers for float literals: a
inline word big-d 0x3cf10000 end        # count, then 32-bit limbs, low first
inline word bss 0x3c900000 end          # { } lists: their number of cells
inline word incs 0x3c700000 end         # -I directories: path (a / after it), length
inline word xargs 0x3c600000 end        # an extern's parameters as they are read
inline word mstack 0x3c300000 end       # the input under each macro expansion:
                                        # cur, its end, the line

# i table -- the address of entry i
inline word entry swap 64 * + end

# ---- Output ----------------------------------------------------------------

inline word emit
    obuf @ on @ + swap c!
    on on @ 1 + !
end

word type
    with a n in
        n @ for
            a @ n @ + r@ - c@ emit
        end
    end
end

word nl '\n' emit end

word say type nl end

# n -- (n >= 0, in decimal)
word put-dec
    dup 9 > if
        dup 10 / put-dec
    end
    10 % '0' + emit
end

word hex-digit
    dup 10 < if
        '0' +
    else
        'a' + 10 -
    end
end

# n -- (all 64 bits, in hex)
word put-hex
    "0x" type
    with v in
        16 for
            v @ r@ 1 - 4 * shr 15 band hex-digit emit
        end
    end
end

# fd addr n --: all of it
word write-all
    with fd a n in
        while n @ 0 > do
            fd @ a @ n @ sys-write
            dup 1 < if
                drop 1 exit
            end
            a over a @ + !
            n n @ rot - !
        end
    end
end

# ---- Errors ----------------------------------------------------------------
#
# Errors are reported as l2c reports them: "error[CODE]: MESSAGE", the place
# with its source line and a caret under the token, notes and helps, all of
# them at the end with their count.  A message may begin with "[CODE] " to
# name its code; otherwise the code is found from the message, with l2c's
# table.  An error of the parser (in l2c's categories parser_error,
# macro_error, definition_error, import_error and preprocessor_error) does
# not end the compile: the input is skipped to the next definition and
# parsing goes on, up to 20 errors.

inline word dg-buf 0x5c000000 end       # the diagnostics, as printed
inline word nt-buf 0x5d000000 end       # the notes of the one being made,
inline word hp-buf 0x5d100000 end       # and its helps (lines)
inline word src-scr 0x5e000000 end      # a file read for its source line
inline word dg-n 0x200007e0 end         # bytes in dg-buf
inline word dg-errs 0x200007e8 end      # the errors and warnings reported
inline word dg-warns 0x200007f0 end
inline word jb 0x20000800 end           # the parser's place to go on from: its
                                        # return address, rsp, r12, r13, rbp
inline word jb-on 0x20000828 end        # whether one is set
inline word nt-n 0x20000830 end
inline word hp-n 0x20000838 end
inline word cur-def 0x20000840 end      # the definition being parsed (entry)
inline word cur-mac 0x20000848 end      # the macro being read: name, length
inline word cur-mac-n 0x20000850 end
inline word dg-emit 0x20000858 end      # the word being emitted (entry)
inline word dg-col 0x20000860 end       # a place given: column (0: none),
inline word dg-len 0x20000868 end       # caret length and line
inline word dg-line 0x20000870 end
inline word dg-noctx 0x20000878 end     # no parser notes for the next error
inline word dg-max 0x20000880 end       # the errors after which the compile stops
inline word open-line 0x20000888 end    # the place of the next block's opener,
inline word open-col 0x20000890 end     # when not the token's (0: the token's)
inline word ltok 0x20000898 end         # the token before the token: address,
inline word ltok-len 0x200008a0 end     # length, line, file
inline word ltok-line 0x200008a8 end
inline word ltok-file 0x200008b0 end
inline word tl-tok 0x200008b8 end       # the first token outside a definition
inline word tl-len 0x200008c0 end       # that is no form: address, length,
inline word tl-line 0x200008c8 end      # line, file and column
inline word tl-file 0x200008d0 end
inline word tl-col 0x200008d8 end
inline word ncalls 0x200008e0 end       # calls (cl-tab): caller entry, name, length
inline word cl-tab 0x5f000000 end
inline word no-dce 0x200008e8 end       # --no-dce: every word emitted
inline word dsp 0x200008f0 end          # the token the parser dispatched last
inline word dsp-len 0x200008f8 end      # (l2c's: where an error with no place
inline word dsp-line 0x20000900 end     # of its own is): address, length, line,
inline word dsp-file 0x20000908 end     # file
inline word reached 0x5f800000 end      # the words main reaches (a byte each)

# -- 0, and 1 when jb-throw comes back to it
:asm jb-set {
    mov rcx, 0x20000800
    mov rax, [rsp]
    mov [rcx], rax
    lea rax, [rsp + 8]
    mov [rcx + 8], rax
    mov [rcx + 16], r12
    mov [rcx + 24], r13
    mov [rcx + 32], rbp
    sub r12, 8
    mov qword [r12], 0
} ;

:asm jb-throw {
    mov rcx, 0x20000800
    mov r12, [rcx + 16]
    mov r13, [rcx + 24]
    mov rbp, [rcx + 32]
    mov rsp, [rcx + 8]
    sub r12, 8
    mov qword [r12], 1
    jmp [rcx]
} ;

# BEGIN GENERATED DIAGNOSTIC EXPLAIN (tools/gen_diag_codes.py)
# -- addr n: --explain's text of each code, after a line "~~~ CODE"
word dg-explain
    "~~~ cimport-unreadable\ncimport-unreadable\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ compilation-aborted\ncompilation-aborted\ncategory: compilation_error, phase: compile\n\nThe compilation stopped (too many errors, or a failure without a more precise code).\n~~~ compilation-failed\ncompilation-failed\ncategory: compilation_error, phase: compile\n\nThe compilation stopped (too many errors, or a failure without a more precise code).\n~~~ ct-argument-invalid\nct-argument-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-argument-type\nct-argument-type\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-asm-failed\nct-asm-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-collection-empty\nct-collection-empty\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-control-flow-invalid\nct-control-flow-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-diagnostic-raised\nct-diagnostic-raised\ncategory: ct_diagnostic, phase: ct-diagnostic\n\nCompile-time code raised this error on purpose (ct-diagnostic-error and friends).\n~~~ ct-event-handler-invalid\nct-event-handler-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-extern-unavailable\nct-extern-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-index-out-of-range\nct-index-out-of-range\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-jit-failed\nct-jit-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-loop-index-unavailable\nct-loop-index-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n\nnote: `i` is only valid while executing an active `for ... end` loop body\nhelp: move `i` into the body of a `for ... end` loop\nhelp: if you need a manual counter, track it in a variable\n~~~ ct-map-immutable\nct-map-immutable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-map-key-invalid\nct-map-key-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-memory-fault\nct-memory-fault\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code read or wrote memory it may not use: a bad address (a number used as a pointer, memory already freed) or a native stack overflow (deep recursion in :asm code).\n~~~ ct-memory-limit\nct-memory-limit\ncategory: ct_execution_error, phase: ct-execution\n\nParsing and the compile-time code it runs needed more memory than --ct-memory-limit allows (8192 MB by default), or compile-time code could not map the memory it asked for.\n~~~ ct-note-raised\nct-note-raised\nkind: warning\n\n~~~ ct-parser-error-raised\nct-parser-error-raised\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ ct-recursion-limit\nct-recursion-limit\ncategory: ct_execution_error, phase: ct-execution\n\nCompile-time code called itself, directly or not, more deeply than --ct-max-depth allows (1000 nested calls by default): usually a recursive word or macro without a base case.\n~~~ ct-rstack-unbalanced\nct-rstack-unbalanced\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-runtime-call-invalid\nct-runtime-call-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-runtime-only-target\nct-runtime-only-target\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-stack-overflow\nct-stack-overflow\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-stack-underflow\nct-stack-underflow\ncategory: ct_execution_error, phase: ct-execution\n\nA word run at compile time took more values than the compile-time stack held.\n\nnote: a compile-time word popped more values than were available\nhelp: check the stack effect of preceding words\nhelp: add missing literals/values before this operation\n~~~ ct-time-limit\nct-time-limit\ncategory: ct_execution_error, phase: ct-execution\n\nParsing and the compile-time code it runs took longer than --ct-time-limit allows: usually a compile-time loop that does not end.\n~~~ ct-warning-raised\nct-warning-raised\nkind: warning\n\n~~~ ct-word-failed\nct-word-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ ct-word-unavailable\nct-word-unavailable\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ definition-argument-invalid\ndefinition-argument-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-argument-type\ndefinition-argument-type\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-const-invalid\ndefinition-const-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-flags-conflict\ndefinition-flags-conflict\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-kind-invalid\ndefinition-kind-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-modifier-invalid\ndefinition-modifier-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-owned\ndefinition-owned\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ definition-source-invalid\ndefinition-source-invalid\ncategory: definition_error, phase: definition\n\nA definition or a compile-time change to one is invalid: conflicting modifiers, a bad argument to a ct-definition-* word, or a definition owned by someone else.\n~~~ emission-bss-list-invalid\nemission-bss-list-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-compile-only-word\nemission-compile-only-word\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: compile-time-only words cannot be emitted into runtime code\nhelp: replace with a runtime word, or run the caller at compile time\nhelp: remove `compile-only` if runtime use is intended\n~~~ emission-entry-mode-invalid\nemission-entry-mode-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-extern-signature\nemission-extern-signature\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: extern signature metadata does not match declared stack arity\nhelp: align extern type list length with declared input count\n~~~ emission-extern-variadic-count\nemission-extern-variadic-count\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n\nnote: variadic extern lowering requires an explicit literal variadic arg count\nhelp: push a literal count before the variadic extern word\nhelp: example: `2 printf` means two extra variadic arguments\n~~~ emission-inline-invalid\nemission-inline-invalid\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-main-missing\nemission-main-missing\ncategory: emission_error, phase: emit\n\nA program (the default `--artifact exe`) needs a word named `main`.\n~~~ emission-op-unsupported\nemission-op-unsupported\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-symbol-collision\nemission-symbol-collision\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-top-level-form\nemission-top-level-form\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ emission-unknown-word\nemission-unknown-word\ncategory: emission_error, phase: emit\n\nA definition that is compiled into the program uses a word that is not defined. A close name is suggested when there is one. Words are resolved when a definition is emitted, so a forward reference to a word defined later works.\n\nnote: runtime emission could not resolve the referenced word\nhelp: check spelling and ensure the word is defined/imported before use\nhelp: if this word is compile-time only, avoid calling it from runtime code\n~~~ emit-no-input\nemit-no-input\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ eval-sandboxed\neval-sandboxed\ncategory: ct_execution_error, phase: ct-execution\n\nA sandboxed eval (libl2's l2_ctx_set_sandbox) refused code outside the stdlib that would reach past L2: an :asm definition, extern or cimport, a call of a C function, or syscall, call or jmp.  The stdlib's own words still work.\n~~~ event-bus-disabled\nevent-bus-disabled\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ event-handler-failed\nevent-handler-failed\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ event-stream-output-failed\nevent-stream-output-failed\ncategory: event_stream_error, phase: event-stream\n\nThe --events-stream output could not be written.\n~~~ extern-type-invalid\nextern-type-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ frontend-entry-failed\nfrontend-entry-failed\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-entry-unavailable\nfrontend-entry-unavailable\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-header-invalid\nfrontend-header-invalid\ncategory: frontend_error, phase: frontend-header\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-implementation-unavailable\nfrontend-implementation-unavailable\ncategory: frontend_error, phase: frontend-load\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ frontend-invalid-result\nfrontend-invalid-result\ncategory: frontend_error, phase: frontend-entry\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ import-malformed\nimport-malformed\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ import-unreadable\nimport-unreadable\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ import-unresolved\nimport-unresolved\ncategory: import_error, phase: import\n\nAn `import` or `cimport` could not be resolved or read. Imports are searched relative to the importing file, then in the include paths (-I, `.`, `./stdlib` and the compiler's stdlib).\n~~~ integrity-check-failed\nintegrity-check-failed\ncategory: tooling_error, phase: tooling\n\nA tool the compiler needs (nasm, a linker, a C compiler) is missing, or --check-integrity found a problem.\n~~~ internal-ct-exception\ninternal-ct-exception\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: unexpected exception while executing compile-time code\nhelp: re-run with a reduced repro and report this as a compiler bug\n~~~ internal-ct-vm\ninternal-ct-vm\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-emitter\ninternal-emitter\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: the emitter encountered an IR node it cannot lower\nhelp: check preceding macro/rewrite output for malformed ops\n~~~ internal-frontend-marker\ninternal-frontend-marker\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-import-directive\ninternal-import-directive\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-no-preloaded-source\ninternal-no-preloaded-source\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-optimizer\ninternal-optimizer\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n~~~ internal-parser\ninternal-parser\ncategory: internal_error, phase: internal\n\nThe compiler hit a state it should never reach. This is a compiler bug: please report it with a minimal program that shows it.\n\nnote: the parser raised an unexpected internal exception\nhelp: re-run with a minimal reproduction and report this as a compiler bug\n~~~ language-pack-handle-invalid\nlanguage-pack-handle-invalid\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ language-pack-invalid\nlanguage-pack-invalid\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ language-pack-metadata-invalid\nlanguage-pack-metadata-invalid\ncategory: language_pack_error, phase: language-pack-metadata\n\nA language pack could not be registered, found or used.\n~~~ language-pack-unknown\nlanguage-pack-unknown\ncategory: language_pack_error, phase: language-pack\n\nA language pack could not be registered, found or used.\n~~~ lexer-integer-out-of-range\nlexer-integer-out-of-range\ncategory: lexer_error, phase: parse\n\nAn integer literal does not fit 64 bits. Literals from -2^63 to 2^64-1 are accepted; 2^63 and above wrap to negative values (0xffffffffffffffff is -1).\n~~~ lexer-invalid-char-literal\nlexer-invalid-char-literal\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ lexer-invalid-escape\nlexer-invalid-escape\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ lexer-unterminated-char\nlexer-unterminated-char\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ lexer-unterminated-string\nlexer-unterminated-string\ncategory: lexer_error, phase: tokenize\n\nThe source could not be split into tokens: a string, character or number is malformed.\n\nnote: string literal started but was never closed\nhelp: add a closing double quote (\")\nhelp: escape embedded quotes inside strings\n~~~ macro-body-invalid\nmacro-body-invalid\ncategory: macro_error, phase: macro-definition\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-context-unavailable\nmacro-context-unavailable\ncategory: macro_error, phase: macro-definition\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-expansion-limit\nmacro-expansion-limit\ncategory: macro_error, phase: macro-expansion\n\nMacro expansion did not end: a macro expands, directly or not, into itself (the nesting limit, --macro-expansion-limit), or a compile did more expansions than its budget allows (--max-expansions, a million by default), as a macro that expands into two copies of another, and so on, does.\n~~~ macro-insufficient-arguments\nmacro-insufficient-arguments\ncategory: macro_error, phase: macro-arguments\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ macro-signature-invalid\nmacro-signature-invalid\ncategory: macro_error, phase: macro-expansion\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-duplicate-pattern\nmatch-duplicate-pattern\nkind: warning\n\n~~~ match-no-clause\nmatch-no-clause\ncategory: macro_error, phase: match\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-pattern-invalid\nmatch-pattern-invalid\ncategory: macro_error, phase: match\n\nA macro could not be expanded: too few arguments, an expansion that does not end, or an invalid macro body or match pattern.\n~~~ match-runtime\nmatch-runtime\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ parser-asm-invalid\nparser-asm-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-bss-list-invalid\nparser-bss-list-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-control-frame-invalid\nparser-control-frame-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-control-mismatch\nparser-control-mismatch\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: a control keyword tried to close a different control frame\nhelp: verify proper control flow order: `while ... do ... end`, `if ... else ... end`, `for ... end`\nhelp: check source location notes for where the block was opened\n~~~ parser-control-unclosed\nparser-control-unclosed\ncategory: parser_error, phase: parse\n\nThe file ended with an `if`, `for`, `while`, `begin` or `with` block still open.\n\nnote: control-flow blocks must be explicitly closed\nhelp: add missing `end` tokens for open `if`/`else`/`for`/`while`/`begin` blocks\n~~~ parser-control-underflow\nparser-control-underflow\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: a control keyword appeared without a matching opener\nhelp: ensure `else` follows an `if`, and `do` follows `while`\nhelp: check that every control block starts before it is closed\n~~~ parser-definition-name-missing\nparser-definition-name-missing\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-scan-failed\nparser-definition-scan-failed\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-terminator\nparser-definition-terminator\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-definition-unclosed\nparser-definition-unclosed\ncategory: parser_error, phase: parse\n\nThe file ended inside a definition: an `end` (or `;` for `:asm`) is missing.\n\nnote: a definition was opened but not closed before end-of-file\nhelp: add a matching `end` for the current definition\n~~~ parser-directive-invalid\nparser-directive-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-effect-clause-invalid\nparser-effect-clause-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-extern-invalid\nparser-extern-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-label-invalid\nparser-label-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-literal-invalid\nparser-literal-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-loop-control-outside-loop\nparser-loop-control-outside-loop\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-macro-unterminated\nparser-macro-unterminated\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: macro declarations must end with ';'\nhelp: add ';' at the end of the macro body\n~~~ parser-nested-definition\nparser-nested-definition\ncategory: parser_error, phase: parse\n\nA definition starts inside another one. Definitions cannot nest; usually the `end` of the previous definition is missing.\n~~~ parser-priority-invalid\nparser-priority-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: priority directives must be immediately followed by a definition\nhelp: place `word`, `:asm`, `:py`, or `extern` right after `priority`\n~~~ parser-py-invalid\nparser-py-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-struct-invalid\nparser-struct-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-unexpected-end\nparser-unexpected-end\ncategory: parser_error, phase: parse\n\nAn `end` closes nothing: there is no open definition or block.\n\nnote: `end` must close an active definition or control block\nhelp: remove this `end` or add its matching opener earlier\nhelp: check nesting around `if`/`else`/`for`/`while`/`begin`/`word`\n~~~ parser-unexpected-eof\nparser-unexpected-eof\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n\nnote: the parser reached end-of-file before closing the current construct\nhelp: add the missing closing token such as `end`, `;`, `}`, `)`, or `]`\n~~~ parser-with-invalid\nparser-with-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ parser-word-pointer-invalid\nparser-word-pointer-invalid\ncategory: parser_error, phase: parse\n\nThe token stream does not form valid L2: a definition, control structure or directive is malformed, unbalanced or out of place.\n~~~ preprocessor-directive-invalid\npreprocessor-directive-invalid\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ preprocessor-flags-invalid\npreprocessor-flags-invalid\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ preprocessor-unterminated-conditional\npreprocessor-unterminated-conditional\ncategory: preprocessor_error, phase: preprocess\n\nA preprocessor directive (`#if`, `#ifdef`, `#else`, `#endif`, `flags`) is malformed or a conditional is not closed.\n~~~ py-definition-failed\npy-definition-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ recovery-module-removed\nrecovery-module-removed\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-operation-unavailable\nrecovery-operation-unavailable\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-restore-point-invalid\nrecovery-restore-point-invalid\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ recovery-retry-limit-exceeded\nrecovery-retry-limit-exceeded\ncategory: recovery_error, phase: recovery\n\nAn error handler (ct-recovery-*) misused the recovery API.\n~~~ reference-unknown\nreference-unknown\ncategory: reference_error, phase: lint\n\n--check-references found a call or `&name` of a word that does not exist, in a definition or macro body. Without the flag this is reported only if the definition is emitted or run.\n~~~ rewrite-control-invalid\nrewrite-control-invalid\ncategory: rewrite_error, phase: rewrite-control\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-expansion-limit\nrewrite-expansion-limit\ncategory: rewrite_error, phase: rewrite-application\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-guard-failed\nrewrite-guard-failed\ncategory: rewrite_error, phase: rewrite-guard\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-handle-invalid\nrewrite-handle-invalid\ncategory: rewrite_error, phase: rewrite-mutation\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-input-invalid\nrewrite-input-invalid\ncategory: rewrite_error, phase: rewrite-input\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-loop-detected\nrewrite-loop-detected\ncategory: rewrite_error, phase: rewrite-loop\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-max-steps\nrewrite-max-steps\ncategory: rewrite_error, phase: rewrite-max-steps\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-mutation-invalid\nrewrite-mutation-invalid\ncategory: rewrite_error, phase: rewrite-mutation\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-name-invalid\nrewrite-name-invalid\ncategory: rewrite_error, phase: rewrite-registration\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-pattern-invalid\nrewrite-pattern-invalid\ncategory: rewrite_error, phase: rewrite-registration\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-query-ambiguous\nrewrite-query-ambiguous\ncategory: rewrite_error, phase: rewrite-query\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ rewrite-query-invalid\nrewrite-query-invalid\ncategory: rewrite_error, phase: rewrite-query\n\nA rewrite rule (ct-rewrite-*) is invalid or failed while it ran.\n~~~ source-cursor-eof\nsource-cursor-eof\ncategory: reader_error, phase: frontend-source\n\nA frontend read past the end of its source cursor.\n~~~ source-cursor-invalid-argument\nsource-cursor-invalid-argument\ncategory: frontend_error, phase: frontend-source\n\nA custom frontend (a `frontend` header naming an implementation and an entry word) could not be loaded or did not return a token list.\n~~~ static-assertion-failed\nstatic-assertion-failed\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ syntax-binding-unbound\nsyntax-binding-unbound\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ syntax-escape-invalid\nsyntax-escape-invalid\ncategory: lexer_error, phase: quotation\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ syntax-quotation-runtime\nsyntax-quotation-runtime\ncategory: emission_error, phase: emit\n\nCode generation failed: the program uses a word that does not exist, a compile-time-only word, a construct only compile time supports, or an extern call it cannot lower.\n~~~ syntax-splice-invalid\nsyntax-splice-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ syntax-unterminated-quotation\nsyntax-unterminated-quotation\ncategory: lexer_error, phase: quotation\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ token-hook-failed\ntoken-hook-failed\ncategory: lexer_error, phase: token-hook\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ token-hook-handler-invalid\ntoken-hook-handler-invalid\ncategory: lexer_error, phase: token-hook\n\nThe source could not be split into tokens: a string, character or number is malformed.\n~~~ tokenizer-config-invalid\ntokenizer-config-invalid\ncategory: ct_execution_error, phase: ct-execution\n\nCode running at compile time failed: a stack underflow, a value of the wrong type, an unknown word, or a call that is not possible at compile time.\n~~~ tool-unavailable\ntool-unavailable\ncategory: tooling_error, phase: tooling\n\nA tool the compiler needs (nasm, a linker, a C compiler) is missing, or --check-integrity found a problem.\n~~~ warning-exit-code\nwarning-exit-code\nkind: lint, off by default (-W exit-code, -W all or --lint)\n\nThe program exits with a constant outside 0..255 (-W exit-code). The kernel keeps only the low 8 bits of an exit status, so `300` exits with 44 and `256` with 0.\n~~~ warning-idiom\nwarning-idiom\nkind: lint, off by default (-W idiom, -W all or --lint)\n\nA sequence that does nothing or never changes (-W idiom): `0 if` (the body never runs), `1 if` or `while 1 do` (always true; an endless loop is `begin ... again`), `dup drop`, `swap swap`, and a `for` loop with an empty body.\n~~~ warning-main-effect\nwarning-main-effect\nkind: lint, off by default (-W main-effect, -W all or --lint)\n\n`main`'s effect comment says it leaves something other than one item (-W main-effect). The program's exit code is the top cell `main` leaves, and 0 when it leaves nothing.\n~~~ warning-redefine\nwarning-redefine\nkind: warning, off by default (-W redefine or -W all)\n\nA word is defined again (-W redefine). The later definition replaces the earlier one for code compiled after it, unless the earlier one has a higher `priority`.\n~~~ warning-self-recursion\nwarning-self-recursion\nkind: lint, off by default (-W self-recursion, -W all or --lint)\n\nA word calls itself before any branch or `ret` (-W self-recursion). The call is compiled as a tail jump, so the word loops forever instead of overflowing the return stack:\n\n    word f f end\n\nGuard the recursive call with a condition.\n~~~ warning-typed-effects\nwarning-typed-effects\nkind: lint, off by default (-W typed-effects, -W all or --lint)\n\nTwo neighbouring words disagree about the type of the top cell (-W typed-effects). Effect comments may tag their items, `# [* | s:cstr] -> [* | n:int]`, and a C function's `char *` argument is a cstr; a string literal leaves a str (an address and a length). The lint compares the tags only where both sides have one:\n\n    \"x\" strlen    # strlen wants one C string address, the literal pushes two cells\n~~~ warning-unreachable\nwarning-unreachable\nkind: lint, off by default (-W unreachable, -W all or --lint)\n\nCode follows `ret`, or a call of `exit`, `die`, `abort` or `abort_msg`, in the same block (-W unreachable). It never runs:\n\n    word f 1 ret 2 end\n~~~ warning-unused\nwarning-unused\nkind: lint, off by default (-W unused, -W all or --lint)\n\nA word defined in the program's own files is never used (-W unused): no definition calls it and its name appears nowhere else in those files.\n~~~ warning-unused-import\nwarning-unused-import\nkind: lint, off by default (-W unused-import, -W all or --lint)\n\nNo word, macro or constant defined by an imported file (or the files it imports) is named in the file that imports it (-W unused-import).\n"
end
# END GENERATED DIAGNOSTIC EXPLAIN

# addr n --: --explain CODE: the code's text printed (exit 0), or an error
# naming the closest code (exit 2), as l2c's
word explain
    dg-explain 0 0 99
    with ca cn ta tn best bn bd in
        cn @ 3 / 1 max 3 min
        with lim in
            0
            with i in
                while i @ tn @ < do
                    # (a line "~~~ CODE", the text up to the next)
                    ta @ i @ + 4 + 0
                    with na nl in
                        while na @ nl @ + c@ '\n' != do nl nl @ 1 + ! end
                        na @ nl @ + 1 + 0
                        with xa xl in
                            while xa @ xl @ + ta @ tn @ + < if xa @ xl @ + 3 "~~~" s= not else 0 end do
                                xl xl @ 1 + !
                            end
                            na @ nl @ ca @ cn @ s= if
                                1 xa @ xl @ write-all 0 exit
                            end
                            ca @ cn @ na @ nl @ lim @ osa
                            with d in
                                d @ bd @ < if 1 else
                                    d @ bd @ == bn @ 0 > and if na @ nl @ best @ bn @ s< else 0 end
                                end
                                if best na @ ! bn nl @ ! bd d @ ! end
                            end
                            i xa @ xl @ + ta @ - !
                        end
                    end
                end
            end
            ct-tb-n @
            with s in
                "error: unknown diagnostic code '" tb-append ca @ cn @ tb-append "'" tb-append
                bd @ lim @ <= if
                    "; did you mean '" tb-append best @ bn @ tb-append "'?" tb-append
                end
                "\n" tb-append
                2 ct-tb s @ + ct-tb-n @ s @ - write-all
            end
            2 exit
        end
    end
end

# l2c's tables: a message's code (the first code whose text it contains),
# a code's category, and a code's note and helps.
word dg-needles
    "unterminated string literal\tlexer-unterminated-string\ninteger division overflow or division by zero\tct-argument-invalid\nunclosed definition at EOF\tparser-definition-unclosed\n' without a matching '\tparser-control-underflow\n' outside a loop\tparser-loop-control-outside-loop\ndefinition name missing after\tparser-definition-name-missing\nunterminated macro definition\tparser-macro-unterminated\nduring emission\temission-unknown-word\ncompile-time only and cannot be used at runtime\temission-compile-only-word\nunknown word '\tct-word-unavailable\nhas no compile-time definition\tct-word-unavailable\nstack underflow\tct-stack-underflow\nis compile-time only and cannot be used at runtime\temission-compile-only-word\nstatic assertion failed\tstatic-assertion-failed\nused outside of a for loop\tct-loop-index-unavailable\nis runtime-only\tct-runtime-only-target\ncould not be run at compile time\tct-asm-failed\nexpected integer on compile-time stack\tct-argument-type\nexpected string on compile-time stack\tct-argument-type\n expects \tct-argument-type\nunexpected 'end'\tparser-unexpected-end\nparser-control-mismatch\tparser-control-mismatch\nparser-definition-name-missing\tparser-definition-name-missing\nparser-loop-control-outside-loop\tparser-loop-control-outside-loop\nparser-control-underflow\tparser-control-underflow\nparser-unexpected-end\tparser-unexpected-end\nmacro-signature-invalid\tmacro-signature-invalid\nlexer-unterminated-string\tlexer-unterminated-string\nparser-py-invalid\tparser-py-invalid\nmatch-pattern-invalid\tmatch-pattern-invalid\ndefinition-source-invalid\tdefinition-source-invalid\nct-runtime-only-target\tct-runtime-only-target\ndefinition-owned\tdefinition-owned\nevent-handler-failed\tevent-handler-failed\nevent-stream-output-failed\tevent-stream-output-failed\nmacro-expansion-limit\tmacro-expansion-limit\nemission-main-missing\temission-main-missing\nct-rstack-unbalanced\tct-rstack-unbalanced\nrewrite-expansion-limit\trewrite-expansion-limit\nreference-unknown\treference-unknown\nevent-bus-disabled\tevent-bus-disabled\nemission-op-unsupported\temission-op-unsupported\ntoken-hook-handler-invalid\ttoken-hook-handler-invalid\nexpects a RewriteHandle\trewrite-handle-invalid\nexpects a TokenHookHandle\tlanguage-pack-handle-invalid\nsyntax-escape-invalid\tsyntax-escape-invalid\nsyntax-binding-unbound\tsyntax-binding-unbound\nloops close with 'again'\tparser-control-mismatch\nparser-directive-invalid\tparser-directive-invalid\nemission-top-level-form\temission-top-level-form\nnested definitions are not supported\tparser-nested-definition\nunclosed control structure\tparser-control-unclosed\nnot enough macro parameters\tmacro-insufficient-arguments\n[frontend-header-invalid]\tfrontend-header-invalid\n[frontend-implementation-unavailable]\tfrontend-implementation-unavailable\n[frontend-entry-unavailable]\tfrontend-entry-unavailable\n[frontend-entry-failed]\tfrontend-entry-failed\n[frontend-invalid-result]\tfrontend-invalid-result\n[import-malformed]\timport-malformed\n[import-unresolved]\timport-unresolved\n"
end

word dg-cats
    "cimport-unreadable\timport_error\timport\ncompilation-aborted\tcompilation_error\tcompile\ncompilation-failed\tcompilation_error\tcompile\nct-argument-invalid\tct_execution_error\tct-execution\nct-argument-type\tct_execution_error\tct-execution\nct-asm-failed\tct_execution_error\tct-execution\nct-collection-empty\tct_execution_error\tct-execution\nct-control-flow-invalid\tct_execution_error\tct-execution\nct-diagnostic-raised\tct_diagnostic\tct-diagnostic\nct-event-handler-invalid\tct_execution_error\tct-execution\nct-extern-unavailable\tct_execution_error\tct-execution\nct-index-out-of-range\tct_execution_error\tct-execution\nct-jit-failed\tct_execution_error\tct-execution\nct-loop-index-unavailable\tct_execution_error\tct-execution\nct-map-immutable\tct_execution_error\tct-execution\nct-map-key-invalid\tct_execution_error\tct-execution\nct-memory-fault\tct_execution_error\tct-execution\nct-memory-limit\tct_execution_error\tct-execution\nct-parser-error-raised\tparser_error\tparse\nct-recursion-limit\tct_execution_error\tct-execution\nct-rstack-unbalanced\tct_execution_error\tct-execution\nct-runtime-call-invalid\tct_execution_error\tct-execution\nct-runtime-only-target\tct_execution_error\tct-execution\nct-stack-overflow\tct_execution_error\tct-execution\nct-stack-underflow\tct_execution_error\tct-execution\nct-time-limit\tct_execution_error\tct-execution\nct-word-failed\tct_execution_error\tct-execution\nct-word-unavailable\tct_execution_error\tct-execution\ndefinition-argument-invalid\tdefinition_error\tdefinition\ndefinition-argument-type\tdefinition_error\tdefinition\ndefinition-const-invalid\tdefinition_error\tdefinition\ndefinition-flags-conflict\tdefinition_error\tdefinition\ndefinition-kind-invalid\tdefinition_error\tdefinition\ndefinition-modifier-invalid\tdefinition_error\tdefinition\ndefinition-owned\tdefinition_error\tdefinition\ndefinition-source-invalid\tdefinition_error\tdefinition\nemission-bss-list-invalid\temission_error\temit\nemission-compile-only-word\temission_error\temit\nemission-entry-mode-invalid\temission_error\temit\nemission-extern-signature\temission_error\temit\nemission-extern-variadic-count\temission_error\temit\nemission-inline-invalid\temission_error\temit\nemission-main-missing\temission_error\temit\nemission-op-unsupported\temission_error\temit\nemission-symbol-collision\temission_error\temit\nemission-top-level-form\temission_error\temit\nemission-unknown-word\temission_error\temit\nemit-no-input\tct_execution_error\tct-execution\neval-sandboxed\tct_execution_error\tct-execution\nevent-bus-disabled\tct_execution_error\tct-execution\nevent-handler-failed\trecovery_error\trecovery\nevent-stream-output-failed\tevent_stream_error\tevent-stream\nextern-type-invalid\tct_execution_error\tct-execution\nfrontend-entry-failed\tfrontend_error\tfrontend-entry\nfrontend-entry-unavailable\tfrontend_error\tfrontend-entry\nfrontend-header-invalid\tfrontend_error\tfrontend-header\nfrontend-implementation-unavailable\tfrontend_error\tfrontend-load\nfrontend-invalid-result\tfrontend_error\tfrontend-entry\nimport-malformed\timport_error\timport\nimport-unreadable\timport_error\timport\nimport-unresolved\timport_error\timport\nintegrity-check-failed\ttooling_error\ttooling\ninternal-ct-exception\tinternal_error\tinternal\ninternal-ct-vm\tinternal_error\tinternal\ninternal-emitter\tinternal_error\tinternal\ninternal-frontend-marker\tinternal_error\tinternal\ninternal-import-directive\tinternal_error\tinternal\ninternal-no-preloaded-source\tinternal_error\tinternal\ninternal-optimizer\tinternal_error\tinternal\ninternal-parser\tinternal_error\tinternal\nlanguage-pack-handle-invalid\tlanguage_pack_error\tlanguage-pack\nlanguage-pack-invalid\tlanguage_pack_error\tlanguage-pack\nlanguage-pack-metadata-invalid\tlanguage_pack_error\tlanguage-pack-metadata\nlanguage-pack-unknown\tlanguage_pack_error\tlanguage-pack\nlexer-integer-out-of-range\tlexer_error\tparse\nlexer-invalid-char-literal\tlexer_error\ttokenize\nlexer-invalid-escape\tlexer_error\ttokenize\nlexer-unterminated-char\tlexer_error\ttokenize\nlexer-unterminated-string\tlexer_error\ttokenize\nmacro-body-invalid\tmacro_error\tmacro-definition\nmacro-context-unavailable\tmacro_error\tmacro-definition\nmacro-expansion-limit\tmacro_error\tmacro-expansion\nmacro-insufficient-arguments\tmacro_error\tmacro-arguments\nmacro-signature-invalid\tmacro_error\tmacro-expansion\nmatch-no-clause\tmacro_error\tmatch\nmatch-pattern-invalid\tmacro_error\tmatch\nmatch-runtime\temission_error\temit\nparser-asm-invalid\tparser_error\tparse\nparser-bss-list-invalid\tparser_error\tparse\nparser-control-frame-invalid\tparser_error\tparse\nparser-control-mismatch\tparser_error\tparse\nparser-control-unclosed\tparser_error\tparse\nparser-control-underflow\tparser_error\tparse\nparser-definition-name-missing\tparser_error\tparse\nparser-definition-scan-failed\tparser_error\tparse\nparser-definition-terminator\tparser_error\tparse\nparser-definition-unclosed\tparser_error\tparse\nparser-directive-invalid\tparser_error\tparse\nparser-effect-clause-invalid\tparser_error\tparse\nparser-extern-invalid\tparser_error\tparse\nparser-label-invalid\tparser_error\tparse\nparser-literal-invalid\tparser_error\tparse\nparser-loop-control-outside-loop\tparser_error\tparse\nparser-macro-unterminated\tparser_error\tparse\nparser-nested-definition\tparser_error\tparse\nparser-priority-invalid\tparser_error\tparse\nparser-py-invalid\tparser_error\tparse\nparser-struct-invalid\tparser_error\tparse\nparser-unexpected-end\tparser_error\tparse\nparser-unexpected-eof\tparser_error\tparse\nparser-with-invalid\tparser_error\tparse\nparser-word-pointer-invalid\tparser_error\tparse\npreprocessor-directive-invalid\tpreprocessor_error\tpreprocess\npreprocessor-flags-invalid\tpreprocessor_error\tpreprocess\npreprocessor-unterminated-conditional\tpreprocessor_error\tpreprocess\npy-definition-failed\tct_execution_error\tct-execution\nrecovery-module-removed\trecovery_error\trecovery\nrecovery-operation-unavailable\trecovery_error\trecovery\nrecovery-restore-point-invalid\trecovery_error\trecovery\nrecovery-retry-limit-exceeded\trecovery_error\trecovery\nreference-unknown\treference_error\tlint\nrewrite-control-invalid\trewrite_error\trewrite-control\nrewrite-expansion-limit\trewrite_error\trewrite-application\nrewrite-guard-failed\trewrite_error\trewrite-guard\nrewrite-handle-invalid\trewrite_error\trewrite-mutation\nrewrite-input-invalid\trewrite_error\trewrite-input\nrewrite-loop-detected\trewrite_error\trewrite-loop\nrewrite-max-steps\trewrite_error\trewrite-max-steps\nrewrite-mutation-invalid\trewrite_error\trewrite-mutation\nrewrite-name-invalid\trewrite_error\trewrite-registration\nrewrite-pattern-invalid\trewrite_error\trewrite-registration\nrewrite-query-ambiguous\trewrite_error\trewrite-query\nrewrite-query-invalid\trewrite_error\trewrite-query\nsource-cursor-eof\treader_error\tfrontend-source\nsource-cursor-invalid-argument\tfrontend_error\tfrontend-source\nstatic-assertion-failed\tct_execution_error\tct-execution\nsyntax-binding-unbound\tct_execution_error\tct-execution\nsyntax-escape-invalid\tlexer_error\tquotation\nsyntax-quotation-runtime\temission_error\temit\nsyntax-splice-invalid\tct_execution_error\tct-execution\nsyntax-unterminated-quotation\tlexer_error\tquotation\ntoken-hook-failed\tlexer_error\ttoken-hook\ntoken-hook-handler-invalid\tlexer_error\ttoken-hook\ntokenizer-config-invalid\tct_execution_error\tct-execution\ntool-unavailable\ttooling_error\ttooling\nwarning-exit-code\tpromoted_warning\twarning\nwarning-idiom\tpromoted_warning\twarning\nwarning-main-effect\tpromoted_warning\twarning\nwarning-redefine\tpromoted_warning\twarning\nwarning-self-recursion\tpromoted_warning\twarning\nwarning-typed-effects\tpromoted_warning\twarning\nwarning-unreachable\tpromoted_warning\twarning\nwarning-unused\tpromoted_warning\twarning\nwarning-unused-import\tpromoted_warning\twarning\n"
end

word dg-helps
    "parser-unexpected-eof\tthe parser reached end-of-file before closing the current construct\tadd the missing closing token such as `end`, `;`, `}`, `)`, or `]`\t\nlexer-unterminated-string\tstring literal started but was never closed\tadd a closing double quote (\")\tescape embedded quotes inside strings\nparser-unexpected-end\t`end` must close an active definition or control block\tremove this `end` or add its matching opener earlier\tcheck nesting around `if`/`else`/`for`/`while`/`begin`/`word`\nparser-control-underflow\ta control keyword appeared without a matching opener\tensure `else` follows an `if`, and `do` follows `while`\tcheck that every control block starts before it is closed\nparser-control-mismatch\ta control keyword tried to close a different control frame\tverify proper control flow order: `while ... do ... end`, `if ... else ... end`, `for ... end`\tcheck source location notes for where the block was opened\nparser-macro-unterminated\tmacro declarations must end with ';'\tadd ';' at the end of the macro body\t\nparser-definition-unclosed\ta definition was opened but not closed before end-of-file\tadd a matching `end` for the current definition\t\nparser-control-unclosed\tcontrol-flow blocks must be explicitly closed\tadd missing `end` tokens for open `if`/`else`/`for`/`while`/`begin` blocks\t\nparser-priority-invalid\tpriority directives must be immediately followed by a definition\tplace `word`, `:asm`, `:py`, or `extern` right after `priority`\t\nct-loop-index-unavailable\t`i` is only valid while executing an active `for ... end` loop body\tmove `i` into the body of a `for ... end` loop\tif you need a manual counter, track it in a variable\nct-stack-underflow\ta compile-time word popped more values than were available\tcheck the stack effect of preceding words\tadd missing literals/values before this operation\nemission-unknown-word\truntime emission could not resolve the referenced word\tcheck spelling and ensure the word is defined/imported before use\tif this word is compile-time only, avoid calling it from runtime code\nemission-compile-only-word\tcompile-time-only words cannot be emitted into runtime code\treplace with a runtime word, or run the caller at compile time\tremove `compile-only` if runtime use is intended\nemission-extern-variadic-count\tvariadic extern lowering requires an explicit literal variadic arg count\tpush a literal count before the variadic extern word\texample: `2 printf` means two extra variadic arguments\nemission-extern-signature\textern signature metadata does not match declared stack arity\talign extern type list length with declared input count\t\ninternal-emitter\tthe emitter encountered an IR node it cannot lower\tcheck preceding macro/rewrite output for malformed ops\t\ninternal-parser\tthe parser raised an unexpected internal exception\tre-run with a minimal reproduction and report this as a compiler bug\t\ninternal-ct-exception\tunexpected exception while executing compile-time code\tre-run with a reduced repro and report this as a compiler bug\t\n"
end

# tab-a tab-n i -- addr n: field i (from 0) of the line at tab-a (fields
# separated by tabs)
word tab-field
    with a n i in
        begin
            i @ 0 == if
                0
                with k in
                    while k @ n @ < if a @ k @ + c@ dup '\t' != swap '\n' != and else 0 end do
                        k k @ 1 + !
                    end
                    a @ k @ ret
                end
            end
            while n @ 0 > if a @ c@ '\t' != else 0 end do
                a a @ 1 + ! n n @ 1 - !
            end
            a a @ 1 + ! n n @ 1 - !
            i i @ 1 - !
        again
    end
end

# tab-a tab-n key-a key-n -- line-a line-n flag: the line whose first
# field is the key
word tab-find
    with ta tn ka kn in
        begin
            tn @ 0 <= if
                0 0 0 ret
            end
            0
            with k in
                while k @ tn @ < if ta @ k @ + c@ '\n' != else 0 end do
                    k k @ 1 + !
                end
                ta @ k @ 0 tab-field ka @ kn @ s= if
                    ta @ k @ 1 ret
                end
                ta ta @ k @ + 1 + !
                tn tn @ k @ - 1 - !
            end
        again
    end
end

# msg-a msg-n -- code-a code-n: the code of the first needle in the message
# (0 0: none)
word dg-code-of
    dg-needles
    with ma mn ta tn in
        begin
            tn @ 0 <= if
                0 0 ret
            end
            0
            with k in
                while k @ tn @ < if ta @ k @ + c@ '\n' != else 0 end do
                    k k @ 1 + !
                end
                ma @ mn @ ta @ k @ 0 tab-field has-text? if
                    ta @ k @ 1 tab-field ret
                end
                ta ta @ k @ + 1 + !
                tn tn @ k @ - 1 - !
            end
        again
    end
end

# code-a code-n -- flag: an error parsing may go on after
word dg-recoverable?
    with ca cn in
        dg-cats ca @ cn @ tab-find not if
            2drop 0 ret
        end
        1 tab-field
        with a n in
            a @ n @ "parser_error" s= a @ n @ "macro_error" s= or a @ n @ "definition_error" s= or
            a @ n @ "import_error" s= or a @ n @ "preprocessor_error" s= or
        end
    end
end

# addr n --: a note of the error being made (one already there is not
# repeated)
word note+
    with a n in
        nt-buf nt-n @ a @ n @ has-text? if
            ret
        end
        a @ nt-buf nt-n @ + n @ copy-bytes
        nt-buf nt-n @ + n @ + '\n' c!
        nt-n nt-n @ n @ + 1 + !
    end
end

word help+
    with a n in
        a @ hp-buf hp-n @ + n @ copy-bytes
        hp-buf hp-n @ + n @ + '\n' c!
        hp-n hp-n @ n @ + 1 + !
    end
end

# buf n prefix-a prefix-n pad --: each line of the buffer, after the prefix
word dg-lines
    with b n pa pn pad in
        while n @ 0 > do
            0
            with k in
                while b @ k @ + c@ '\n' != do
                    k k @ 1 + !
                end
                "  " type pad @ for ' ' emit end
                pa @ pn @ type b @ k @ type nl
                b b @ k @ + 1 + !
                n n @ k @ - 1 - !
            end
        end
    end
end

# ---- Lints ------------------------------------------------------------------
#
# As l2c's, off by default (-W NAME, -W all, --lint), in its order: the
# definitions of the program's own files (not the stdlib's) are checked by
# their ops, logged while they compile.  An op is 48 bytes: its kind (0
# another, 1 an integer literal, 2 a string literal, 3 a word, 4 a branch
# taken on 0, 5 a jump, 6 a label, 7 a for's start, 8 its end, 9 ret, 10 a
# match's choice of clause, 11 a clause's end, 12 a word's address), its
# value or name (address, length), line, column and file.  Of each
# dictionary entry the table of definitions holds 64 bytes: the address of
# the keyword starting it, its file, its ops' first and end (addresses in
# the log), its line, whether its ops are logged, whether its keyword is in
# its file's text, and where it is reported (the keyword, or for the words
# of a struct, the struct's name).

inline word lint-on 0x20000a60 end      # the lints on, a bit each (lint-bit)
inline word opt-werror 0x20000a68 end   # --Werror
inline word lg-n 0x20000a70 end         # the log's bytes
inline word lg-mute 0x20000a78 end      # > 0: a body copied (a const's, an inline word's)
inline word lg-on 0x20000a80 end        # a definition of the program's is logged
inline word fx-ok 0x20000a88 end        # an effect comment was read (fx-read): the outputs'
inline word fx-out 0x20000a90 end       # count (-1: varying), the tags of the inputs' top
inline word fx-in 0x20000be0 end        # (the inputs' count)
inline word fx-ina 0x20000a98 end       # and of the outputs' (address, length; 0 0: none)
inline word fx-inn 0x20000aa0 end
inline word fx-outa 0x20000aa8 end
inline word fx-outn 0x20000ab0 end
inline word warn-redef 0x20000ab8 end   # -W redefine (-W all, --lint)
inline word nedges 0x20000ac0 end       # the imports (edges)
inline word lw-tab 0x5d600000 end
inline word own-c 0x5d300000 end        # of each file: 0 not known, 1 the stdlib's, 2 the program's
inline word edges 0x5d310000 end        # importer, line, column, target (address, length),
                                        # file imported: 48 bytes each
inline word lg-buf 0x5a000000 end      # (32 MiB, past the tokens read ahead)
inline word lg-pend 0x5d4f0000 end      # labels not logged: the next one logged is theirs
inline word lg-npend 0x20000b68 end
inline word lg-start 0x20000b70 end     # where the definition's ops begin
inline word lg-fo 0x20000b78 end        # the innermost loop's end when it is a for (else -1),
inline word lg-fb 0x20000b80 end        # and whether a break and a continue went to it
inline word lg-fc 0x20000b88 end
inline word lg-gn 0x20000be8 end        # the guards' ops: from 24 MiB into the log
inline word lg-lim 0x20000bf0 end       # where the ops being logged must end
inline word lg-mt 0x5d4e0000 end        # matches: the cells tested, the first and last
inline word lg-mtn 0x20000bf8 end       # guard (each: the next, its ops' start and end)

# addr n -- bit: a lint's (0: none of that name)
word lint-bit
    with a n in
        a @ n @ "self-recursion" s= if 1 ret end
        a @ n @ "unreachable" s= if 2 ret end
        a @ n @ "idiom" s= if 4 ret end
        a @ n @ "typed-effects" s= if 8 ret end
        a @ n @ "exit-code" s= if 16 ret end
        a @ n @ "main-effect" s= if 32 ret end
        a @ n @ "unused" s= if 64 ret end
        a @ n @ "unused-import" s= if 128 ret end
        0
    end
end

# addr n --: -W NAME
word warn-option
    with a n in
        a @ n @ "redefine" s= a @ n @ "all" s= or if warn-redef 1 ! end
        a @ n @ "all" s= if
            lint-on 255 !
        else
            lint-on lint-on @ a @ n @ lint-bit bor !
        end
    end
end

word lint? lint-on @ band 0 != end

# entry -- rec: its record in the table of definitions
word lw-rec dict - 128 / 64 * lw-tab + end

# kind a n line column --: an op logged
word lg-at
    with k a n l c in
        lg-on @ lg-mute @ 0 == and lg-n @ lg-lim @ < and if
            lg-buf lg-n @ +
            with r in
                r @ k @ ! r @ 8 + a @ ! r @ 16 + n @ ! r @ 24 + l @ ! r @ 32 + c @ ! r @ 40 + file @ !
            end
            lg-n lg-n @ 48 + !
            k @ 6 == n @ 0 == and if a @ lg-unpend end
        end
    end
end

# kind a n --: an op at the token
word lg-op tok-line @ tok-column lg-at end

# kind label --: an op going to a label of the compiler's (or placing it)
word lg-lab 0 lg-op end

# label --: a label not logged (an else-chain's if's end, the chain's):
# the ops going to it go to the next label logged
word lg-skip
    lg-on @ lg-mute @ 0 == and if
        lg-npend @ 8 * lg-pend + swap !
        lg-npend lg-npend @ 1 + !
    else
        drop
    end
end

# label --: the labels skipped are this one
word lg-unpend
    with to in
        0
        with i in
            while i @ lg-npend @ < do
                i @ 8 * lg-pend + @
                with from in
                    lg-start @
                    with p in
                        while p @ lg-buf lg-n @ + < do
                            p @ @ dup 4 == swap 5 == or p @ 16 + @ 0 == and p @ 8 + @ from @ == and if
                                p @ 8 + to @ !
                            end
                            p p @ 48 + !
                        end
                    end
                end
                i i @ 1 + !
            end
        end
        lg-npend 0 !
    end
end

# label merged --: an if's end label placed.  The ifs of an else-chain
# end at its first one's end label; one taken out of the chain (an end of
# its own) has its own, unless its parent's end follows right after (as
# l2c's)
word lg-if-end
    with l m in
        m @ if
            last-merged @ if 1 else peek-token "end" s= end
        else 0 end
        if l @ lg-skip else 6 l @ lg-lab end
    end
end

# match --: a guard read, its ops logged apart (from 24 MiB into the log)
# and kept with the match
word lg-guard
    lg-n @ lg-start @ lg-npend @ lg-lim @
    with m sn ss sp sl in
        lg-n lg-gn @ 0x1800000 max ! lg-start lg-buf lg-n @ + ! lg-npend 0 ! lg-lim 0x1ffffc0 !
        lg-n @
        with gs in
            -1 2 0 block-body 6 expect
            lg-mtn @ 24 * lg-mt +
            with g in
                g @ 0 ! g @ 8 + gs @ ! g @ 16 + lg-n @ !
                lg-mtn lg-mtn @ 3 + !
                m @ 8 + @ 0 == if m @ 8 + g @ ! else m @ 16 + @ g @ ! end
                m @ 16 + g @ !
            end
            lg-gn lg-n @ !
        end
        lg-n sn @ ! lg-start ss @ ! lg-npend sp @ ! lg-lim sl @ !
    end
end

# n --: __with_leave, once for each of n frames
word lg-leaves
    for 3 "__with_leave" lg-op end
end

# kind --: an op of no value at the token
word lg-op0 0 0 lg-op end

# entry --: a word called (not a macro, a const, or an immediate word or macro run
# while the definition is read)
word lg-call
    dup 112 + @ 3 band swap 32 + @
    with imm k in
        k @ 1 == k @ 4 == or k @ 5 == or k @ 6 == imm @ and or not if
            3 tok @ tok-len @ lg-op
        end
    end
end

# entry --: a const's value (its token), as a literal at its definition
word lg-const
    with e in
        lg-on @ lg-mute @ 0 == and if
            tok @ c@ '"' == if
                2 0 0
            else tok @ c@ '\'' == if
                1 char-value 0
            else
                parse-number if 1 swap else drop 16 0 end 0
            end end
            e @ 56 + @ 40 shr tok-column file @
            with k v n l c f in
                file e @ 56 + @ 0xffffffffff band !
                k @ v @ n @ l @ c @ lg-at
                file f @ !
            end
        end
    end
end

# file -- flag: one of the program's own (not in a directory named stdlib,
# as l2c's stdlib)
word own-file?
    with f in
        f @ 0 == if 0 ret end
        f @ @ c@ '<' == if 0 ret end
        f @ files - 64 / own-c +
        with oc in
            oc @ c@ if oc @ c@ 2 == ret end
            f @ file-abs-path str-text "/stdlib/" has-text? if 1 else 2 end
            oc over c!
            2 ==
        end
    end
end

# entry --: the definition's place in the table: the keyword before its
# name (the token) and its file
word lw-note
    lw-rec
    with r in
        r @ 0 ! r @ 8 + file @ ! r @ 40 + 0 ! r @ 48 + 0 ! r @ 56 + 0 !
        file @ if
            tok @ file @ 40 + @ > tok @ file @ 32 + @ < and
            with intext in
                # (the keyword: the token before the name, in a text the
                # compiler made too, up to a NUL)
                tok @ tok-line @ intext @ if file @ 40 + @ else tok @ 256 - end
                with p l st in
                    while p @ st @ > if p @ 1 - c@ dup c-space? swap 0 != and else 0 end do
                        p p @ 1 - ! p @ c@ '\n' == if l l @ 1 - ! end
                    end
                    while p @ st @ > if p @ 1 - c@ dup c-space? not swap 0 != and else 0 end do p p @ 1 - ! end
                    r @ p @ !
                    intext @ if
                        r @ 32 + l @ ! r @ 48 + 1 ! r @ 56 + p @ !
                    else gen-at @ if tok @ gen-at 24 + @ >= tok @ gen-at 32 + @ < and else 0 end if
                        r @ 8 + gen-at 8 + @ ! r @ 32 + gen-at 16 + @ ! r @ 56 + gen-at @ !
                    end end
                end
            end
        end
    end
end

# entry -- saved: its ops logged from here when it is the program's
word lg-begin
    lg-on @ lg-mute @
    with e on mu in
        lg-mute 0 !
        # (a definition of a text the compiler made, not in a file, is
        # not: l2c places it where the text came from)
        lg-on 1 ! lg-npend 0 !
        e @ lw-rec 16 + lg-buf lg-n @ + !
        lg-start lg-buf lg-n @ + !
        on @ mu @ 16 shl bor
    end
end

# entry saved --: its ops' end
word lg-end
    with e sv in
        lg-on @ if
            e @ lw-rec
            with r in
                r @ 24 + lg-buf lg-n @ + !
                r @ 40 + 1 !
            end
        end
        lg-on sv @ 0xffff band ! lg-mute sv @ 16 shr !
    end
end

# addr n bit --: the side of an effect ([...]) counted: -1 varying (a ...),
# else its items (separated by , or |, other than *)
word fx-count
    with a n in
        0
        with i in
            while i @ 2 + n @ < do
                a @ i @ + 3 "..." s= if -1 ret end
                i i @ 1 + !
            end
        end
        0 0
        with k st in
            0
            with i in
                while i @ n @ <= do
                    i @ n @ == if 1 else a @ i @ + c@ dup ',' == swap '|' == or end if
                        a @ st @ + i @ st @ - fx-trim
                        with ta tn in
                            tn @ 0 > if tn @ 1 == if ta @ c@ '*' == else 0 end not else 0 end if k k @ 1 + ! end
                        end
                        st i @ 1 + !
                    end
                    i i @ 1 + !
                end
            end
            k @
        end
    end
end

# addr n -- addr n: without the white space around it
word fx-trim
    with a n in
        while n @ 0 > if a @ c@ c-space? else 0 end do a a @ 1 + ! n n @ 1 - ! end
        while n @ 0 > if a @ n @ + 1 - c@ c-space? else 0 end do n n @ 1 - ! end
        a @ n @
    end
end

# addr n -- addr n: the :type of a side's top item ([* | s:cstr] gives
# cstr; 0 0: none)
word fx-tag
    with a n in
        0 0 0
        with ta tn st in
            0
            with i in
                while i @ n @ <= do
                    i @ n @ == if 1 else a @ i @ + c@ dup ',' == swap '|' == or end if
                        a @ st @ + i @ st @ - fx-trim
                        with xa xn in
                            xn @ 0 > if xn @ 1 == if xa @ c@ '*' == else 0 end not else 0 end if
                                ta xa @ ! tn xn @ !
                            end
                        end
                        st i @ 1 + !
                    end
                    i i @ 1 + !
                end
            end
            tn @ 0 == if 0 0 ret end
            0
            with i in
                while i @ 2 + tn @ < do
                    ta @ i @ + 3 "..." s= if 0 0 ret end
                    i i @ 1 + !
                end
            end
            0
            with i in
                while i @ tn @ < if ta @ i @ + c@ ':' != else 0 end do i i @ 1 + ! end
                i @ tn @ == if 0 0 ret end
                ta @ i @ + 1 + tn @ i @ - 1 - fx-trim
                dup 0 == if drop drop 0 0 end
            end
        end
    end
end

# addr n -- flag: the line's comment (after its first #) documents an effect, the
# inputs and outputs in brackets, an arrow between them
# (fx-ok and the rest set)
word fx-line
    with a n in
        0
        with i in
            while i @ n @ < if a @ i @ + c@ '#' != else 0 end do i i @ 1 + ! end
            i @ n @ == if 0 ret end
            i i @ 1 + !
            while i @ n @ < do
                a @ i @ + c@ '[' == if
                    i @ 1 +
                    with j in
                        while j @ n @ < if a @ j @ + c@ ']' != else 0 end do j j @ 1 + ! end
                        j @ n @ == if 0 ret end
                        j @ 1 +
                        with q in
                            while q @ n @ < if a @ q @ + c@ c-space? else 0 end do q q @ 1 + ! end
                            n @ q @ - 2 >= if a @ q @ + 2 "->" s= else 0 end if
                                q q @ 2 + !
                                while q @ n @ < if a @ q @ + c@ c-space? else 0 end do q q @ 1 + ! end
                                q @ n @ < if a @ q @ + c@ '[' == else 0 end if
                                    q @ 1 +
                                    with k in
                                        while k @ n @ < if a @ k @ + c@ ']' != else 0 end do k k @ 1 + ! end
                                        k @ n @ < if
                                            fx-ok 1 !
                                            a @ i @ + 1 + j @ i @ - 1 - fx-count fx-in swap !
                                            a @ q @ + 1 + k @ q @ - 1 - fx-count fx-out swap !
                                            a @ i @ + 1 + j @ i @ - 1 - fx-tag fx-inn swap ! fx-ina swap !
                                            a @ q @ + 1 + k @ q @ - 1 - fx-tag fx-outn swap ! fx-outa swap !
                                            1 ret
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                i i @ 1 + !
            end
            0
        end
    end
end

# addr n -- flag: a line of definition modifiers (inline, preserve,
# runtime, priority N), which may sit between a comment and its definition
word fx-modifiers?
    with a n in
        0 0
        with i items in
            while i @ n @ < if a @ i @ + c@ c-space? else 0 end do i i @ 1 + ! end
            while i @ n @ < do
                0
                with m in
                    n @ i @ - 6 >= if a @ i @ + 6 "inline" s= else 0 end if i i @ 6 + ! m 1 ! end
                    m @ not if n @ i @ - 8 >= if a @ i @ + 8 "preserve" s= else 0 end if i i @ 8 + ! m 1 ! end end
                    m @ not if n @ i @ - 7 >= if a @ i @ + 7 "runtime" s= else 0 end if i i @ 7 + ! m 1 ! end end
                    m @ not if n @ i @ - 8 >= if a @ i @ + 8 "priority" s= else 0 end if
                        i @ 8 +
                        with j in
                            j @ n @ >= if 0 ret end
                            a @ j @ + c@ c-space? not if 0 ret end
                            while j @ n @ < if a @ j @ + c@ c-space? else 0 end do j j @ 1 + ! end
                            j @ n @ < if a @ j @ + c@ '-' == else 0 end if j j @ 1 + ! end
                            j @ n @ >= if 0 ret end
                            a @ j @ + c@ digit-value 10 < not if 0 ret end
                            while j @ n @ < if a @ j @ + c@ digit-value 10 < else 0 end do j j @ 1 + ! end
                            i j @ ! m 1 !
                        end
                    end end
                    m @ not if 0 ret end
                    items items @ 1 + !
                    while i @ n @ < if a @ i @ + c@ c-space? else 0 end do i i @ 1 + ! end
                end
            end
            items @ 0 >
        end
    end
end

# entry --: the effect comment of the definition, on its keyword's
# line or in the comment block just above it (fx-ok 0: none)
word fx-read
    fx-ok 0 ! fx-in 0 ! fx-out 0 ! fx-ina 0 ! fx-inn 0 ! fx-outa 0 ! fx-outn 0 !
    dup lw-rec
    with e r in
        r @ @ 0 == r @ 48 + @ 0 == or if ret end
        r @ 8 + @ 40 + @ r @ @
        with st kw in
            # (the name after the keyword)
            kw @
            with p in
                while p @ c@ c-space? not if p @ c@ 0 != else 0 end do p p @ 1 + ! end
                while p @ c@ c-space? do p p @ 1 + ! end
                p @ e @ 8 + @ e @ @ e @ 8 + @ s= not if ret end
            end
            # (the lines: starts and lengths, the keyword's first, at fx-lines)
            kw @
            with ls in
                while ls @ st @ > if ls @ 1 - c@ '\n' != else 0 end do ls ls @ 1 - ! end
                kw @
                with le in
                    while le @ c@ '\n' != if le @ c@ 0 != else 0 end do le le @ 1 + ! end
                    fx-lines ls @ ! fx-lines 8 + le @ ls @ - !
                end
                1
                with cnt in
                    while ls @ st @ > cnt @ 40 < and do
                        ls @ 1 -
                        with pe in
                            pe @
                            with ps in
                                while ps @ st @ > if ps @ 1 - c@ '\n' != else 0 end do ps ps @ 1 - ! end
                                ps @
                                with t in
                                    while t @ pe @ < if t @ c@ c-space? else 0 end do t t @ 1 + ! end
                                    t @ pe @ >= if 1 else t @ c@ '#' != end if
                                        cnt @ 1 == if ps @ pe @ ps @ - fx-modifiers? else 0 end if
                                            fx-lines cnt @ 16 * + ps @ ! fx-lines cnt @ 16 * + 8 + pe @ ps @ - !
                                            cnt cnt @ 1 + ! ls ps @ !
                                        else
                                            ls st @ !
                                        end
                                    else
                                        fx-lines cnt @ 16 * + ps @ ! fx-lines cnt @ 16 * + 8 + pe @ ps @ - !
                                        cnt cnt @ 1 + ! ls ps @ !
                                    end
                                end
                            end
                        end
                    end
                    # (a #name [...] -> [...] header first, another comment line
                    # when there is none)
                    1
                    with hdr in
                        while hdr @ 0 >= do
                            0
                            with i in
                                while i @ cnt @ < do
                                    fx-lines i @ 16 * + dup @ swap 8 + @
                                    with la ln in
                                        hdr @ if la @ ln @ fx-header? else 1 end if
                                            la @ ln @ fx-line if ret end
                                        end
                                    end
                                    i i @ 1 + !
                                end
                            end
                            hdr hdr @ 1 - !
                        end
                    end
                end
            end
        end
    end
end

inline word fx-lines 0x5d360000 end     # fx-read's lines (start, length)

# addr n -- flag: a #NAME [ header line
word fx-header?
    with a n in
        0
        with i in
            while i @ n @ < if a @ i @ + c@ '#' != else 0 end do i i @ 1 + ! end
            i @ n @ == if 0 ret end
            i i @ 1 + !
            i @
            with q0 in
                while i @ n @ < if a @ i @ + c@ dup c-space? not over '#' != and swap '[' != and else 0 end do
                    i i @ 1 + !
                end
                i @ q0 @ == i @ n @ >= or if 0 ret end
                a @ i @ + c@ dup ' ' == swap '\t' == or not if 0 ret end
                while i @ n @ < if a @ i @ + c@ dup ' ' == swap '\t' == or else 0 end do i i @ 1 + ! end
                i @ n @ < if a @ i @ + c@ '[' == else 0 end
            end
        end
    end
end

# entry -- addr n: the tag a word takes on top (0 0: none): cstr for a C
# function whose last argument is a char pointer, else its effect comment's
word in-tag
    dup 0 == if drop 0 0 ret end
    dup 32 + @ 7 == if extern-cstr? if "cstr" else 0 0 end ret end
    fx-read fx-ok @ if fx-ina @ fx-inn @ else 0 0 end
end

# entry -- addr n: the tag a word leaves on top (0 0: none)
word out-tag
    dup 0 == if drop 0 0 ret end
    dup 32 + @ 7 == if drop 0 0 ret end
    fx-read fx-ok @ if fx-outa @ fx-outn @ else 0 0 end
end

# entry -- flag: an extern whose last argument is char * (or const char *)
word extern-cstr?
    lw-rec @
    with p in
        p @ 0 == if 0 ret end
        # (its declaration, from the keyword to the ) on its line)
        while p @ c@ '(' != if p @ c@ '\n' != p @ c@ 0 != and else 0 end do p p @ 1 + ! end
        p @ c@ '(' != if 0 ret end
        p @ 1 +
        with q in
            while q @ c@ ')' != if q @ c@ '\n' != q @ c@ 0 != and else 0 end do q q @ 1 + ! end
            q @ c@ ')' != if 0 ret end
            # (the last parameter, its name taken off)
            q @
            with st in
                while st @ p @ > if st @ 1 - c@ ',' != st @ 1 - c@ '(' != and else 0 end do st st @ 1 - ! end
                st @ q @ st @ - fx-trim
                with a n in
                    n @ 0 == if 0 ret end
                    a @ n @ + 1 - c@ '*' != if
                        while n @ 0 > if a @ n @ + 1 - c@ dup alnum? swap '_' == or else 0 end do n n @ 1 - ! end
                    end
                    ct-tb-n @
                    with s in
                        n @ for
                            a @ n @ + r@ - c@ dup ' ' != over '\t' != and if tb-byte else drop end
                        end
                        ct-tb s @ + ct-tb-n @ s @ -
                        with ta tn in
                            ta @ tn @ "char*" s= ta @ tn @ "constchar*" s= or
                        end
                        ct-tb-n s @ !
                    end
                end
            end
        end
    end
end

# name-addr name-n message-addr message-n file line column length --: a
# lint's report (an error with --Werror)
# rec -- column: of a definition's keyword (1 when not known)
word lw-col
    56 + @ dup if col-of else drop 1 end
end

word lint-report
    with na nn ma mn f l c n in
        ct-tb-n @
        with s in
            "warning-" tb-append na @ nn @ tb-append
            s @ tb-take str-text
        end
        ma @ mn @
        f @ file-abs-path str-text
        with ca cn ma2 mn2 pa pn in
            opt-werror @ if "error" else "warning" end ca @ cn @ ma2 @ mn2 @ pa @ pn @ l @ c @ n @ 1 max dg-render
        end
        opt-werror @ if dg-errs dg-errs @ 1 + ! else dg-warns dg-warns @ 1 + ! end
    end
end

# name-addr name-n op length --: a lint's report at an op (ct-tb from s on
# holds the message)
word lint-at-op
    with na nn o n in
        na @ nn @ lint-s @ tb-take str-text o @ 40 + @ o @ 24 + @ o @ 32 + @ n @ lint-report
    end
end

inline word lint-s 0x20000ac8 end       # where the message being made starts in ct-tb

# addr n -- flag: a word after which a path does not go on
word exit-word?
    with a n in
        a @ n @ "exit" s= a @ n @ "die" s= or a @ n @ "abort" s= or a @ n @ "abort_msg" s= or
    end
end

# n -- digits: of its decimal form (a - counting)
word dec-len
    dup 0 < if 0 swap - dec-width 1 + else dec-width end
end

# ---- The stack effect check ------------------------------------------------
# As l2c's: every definition's data stack effect is followed without running
# it, on its ops (the log): each path through it with its depth (literals,
# the words it calls, each with its own effect, for counts, branch
# conditions, list literals); every path must leave the same depth, which
# must be what its [...] -> [...] comment (or a declared effect) says, and
# a word may not reach deeper than the inputs its comment lists.  An :asm
# word's effect is read from its add/sub of r12 and its [r12 + N] operands,
# a compile-time built-in's from the compile-time reference.  Problems are
# warnings ("warning: stack effect: word 'NAME' ...").

inline word fx-tab 0x5d800000 end       # of each definition (64 bytes): computed, kind
                                        # (0 none, 1 an effect, 2 no return), net, needs
                                        # (-1 not known), busy, inexact, note (a string)
inline word fx-taint 0x5d4f8000 end     # the definitions followed: one taken from a
                                        # comment or a busy one used (a cell each)
inline word fx-scr 0x5da00000 end       # each definition's work (to 0x5e000000)
inline word fx-sp 0x20000b98 end        # the work's free memory
inline word fx-td 0x20000ba0 end        # the definitions followed (fx-taint)
inline word opt-nofx 0x20000ba8 end     # --no-stack-check, --fast-build
inline word fd-c 0x20000bb0 end         # a definition's effect: a comment, inputs and
inline word fd-hi 0x20000bb8 end        # outputs given, their counts, declared
inline word fd-ho 0x20000bc0 end        # (ct-definition-set-effect)
inline word fd-in 0x20000bc8 end
inline word fd-out 0x20000bd0 end
inline word fd-x 0x20000bd8 end

word fx-rec dict - 128 / 64 * fx-tab + end

# entry --: its effect (fd-*), from its comment and a declared one
word fx-decl
    dup fx-read
    fd-c fx-ok @ ! fd-hi fx-ok @ if fx-in @ 0 >= else 0 end ! fd-ho fx-ok @ if fx-out @ 0 >= else 0 end !
    fd-in fd-hi @ if fx-in @ else 0 end ! fd-out fd-ho @ if fx-out @ else 0 end ! fd-x 0 !
    effect-of
    with r in
        r @ if
            fd-hi r @ 8 + @ 0 >= ! fd-ho r @ 16 + @ 0 >= !
            fd-in r @ 8 + @ 0 max ! fd-out r @ 16 + @ 0 max !
            fd-x fd-hi @ fd-ho @ and !
        end
    end
end

# entry -- kind net needs: its declared (or commented) effect, none when it
# does not give both sides
word fx-declared
    fx-decl
    fd-hi @ fd-ho @ and if 1 fd-out @ fd-in @ - fd-in @ else 0 0 -1 end
end

# entry -- flag: its comment says its effect varies (a ... side)
word fx-varying?
    fx-decl fd-c @ fd-hi @ fd-ho @ and not and
end

# n --: as %+d
word tb-sdec
    dup 0 >= if "+" tb-append end tb-dec
end

# entry rec --: a problem of the definition (the last one kept)
word fx-problem
    swap fx-rec 48 + swap !
end

# entry net needs --: the effect found against the one its comment gives
word fx-compare
    with e net needs in
        e @ fx-decl
        fd-hi @ fd-ho @ and not if ret end
        fd-out @ fd-in @ -
        with expected in
            fd-x @ if "declares" else "has the comment" end
            with ha hn in
                expected @ net @ != if
                    ct-tb-n @
                    with s in
                        ha @ hn @ tb-append " [" tb-append fd-in @ tb-dec " in] -> [" tb-append fd-out @ tb-dec
                        " out] (net " tb-append expected @ tb-sdec ") but its net effect is " tb-append net @ tb-sdec
                        e @ s @ tb-take fx-problem
                    end
                    ret
                end
                needs @ 0 >= needs @ fd-in @ > and if
                    ct-tb-n @
                    with s in
                        ha @ hn @ tb-append " [" tb-append fd-in @ tb-dec " in] but reads " tb-append needs @ tb-dec
                        " cells below its entry (it uses values its caller did not pass)" tb-append
                        e @ s @ tb-take fx-problem
                    end
                end
            end
        end
    end
end

# addr n -- flag: a word that does not return
word fx-noret?
    with a n in
        a @ n @ "exit" s= a @ n @ "ct-parser-error" s= or a @ n @ "ct-parser-error-at" s= or
        a @ n @ "ct-diagnostic-raise" s= or a @ n @ "ct-recovery-jump" s= or a @ n @ "ct-diagnostic-error" s= or
        a @ n @ "ct-diagnostic-error-at" s= or a @ n @ "die" s= or a @ n @ "abort" s= or
    end
end

# addr n word-addr word-n -- flag: the text starts with the word (not
# followed by a letter, digit or _)
word fx-word-at?
    with a n ca cn in
        n @ cn @ < if 0 ret end
        a @ cn @ ca @ cn @ s= not if 0 ret end
        n @ cn @ == if 1 ret end
        a @ cn @ + c@ dup alnum? swap '_' == or not
    end
end

# addr n -- addr n: past the white space
word fx-skip
    with a n in
        while n @ 0 > if a @ c@ c-space? else 0 end do a a @ 1 + ! n n @ 1 - ! end
        a @ n @
    end
end

# addr n -- value addr n ok: a decimal number (strtol's: its digits)
word fx-num
    with a n in
        n @ 0 == if 0 a @ n @ 0 ret end
        a @ c@ digit-value 10 < not if 0 a @ n @ 0 ret end
        0
        with v in
            while n @ 0 > if a @ c@ digit-value 10 < else 0 end do
                v v @ 10 * a @ c@ '0' - + ! a a @ 1 + ! n n @ 1 - !
            end
            v @ a @ n @ 1
        end
    end
end

inline word fx-line-buf 0x5d4fc000 end  # an :asm line, lowercase

# addr n -- net needs ok: the effect of an :asm body that only moves r12 by
# constants on its one path (needs -1: an address not a constant offset of
# r12); not ok when it sets r12 another way, calls, or branches around its
# moves
word fx-asm-effect
    0 0 1 0 0
    with p left cells need nk jumps moves in
        while left @ 0 > do
            # (the line, up to a ;, lowercase)
            0
            with ln in
                while ln @ left @ < if p @ ln @ + c@ '\n' != else 0 end do ln ln @ 1 + ! end
                0
                with cn in
                    while cn @ ln @ < if p @ cn @ + c@ ';' != cn @ 511 < and else 0 end do
                        p @ cn @ + c@ dup 'A' >= over 'Z' <= and if 32 + end
                        fx-line-buf cn @ + swap c!
                        cn cn @ 1 + !
                    end
                    ln @ left @ < if ln ln @ 1 + ! end
                    p p @ ln @ + ! left left @ ln @ - !
                    fx-line-buf cn @ fx-skip
                    with s sn in
                        s @ 0
                        with m ml in
                            while ml @ sn @ < if s @ ml @ + c@ alnum? else 0 end do ml ml @ 1 + ! end
                            ml @ sn @ < if s @ ml @ + c@ c-space? else 0 end
                            with ws in
                                ml @ 4 == if m @ 4 "call" s= ws @ ml @ sn @ == or and else 0 end if 0 0 0 ret end
                                ml @ 2 >= if m @ c@ 'j' == ws @ and else 0 end if
                                    1
                                    with all in
                                        ml @ for m @ r@ 1 - + c@ alpha? not if all 0 ! end end
                                        all @ if jumps 1 ! end
                                    end
                                end
                                s @ ml @ + sn @ ml @ - fx-skip
                                with a an in
                                    ws @ if a @ an @ "r12" fx-word-at? else 0 end
                                    with r12 in
                                        r12 @ ml @ 3 == and if
                                            m @ 3 "add" s= m @ 3 "sub" s= or m @ 3 "lea" s= or
                                        else 0 end
                                        if
                                            a @ 3 + an @ 3 - fx-skip
                                            with q qn in
                                                qn @ 0 > if q @ c@ ',' == else 0 end if
                                                    q @ 1 + qn @ 1 - fx-skip qn swap ! q swap !
                                                    0 0 0
                                                    with pops ok amount in
                                                        m @ c@ 'l' != if
                                                            q @ qn @ fx-num
                                                            with v ea en vok in
                                                                vok @ if
                                                                    ea @ en @ fx-skip nip 0 == ok swap !
                                                                    amount v @ ! pops m @ c@ 'a' == !
                                                                end
                                                            end
                                                        else
                                                            qn @ 0 > if q @ c@ '[' == else 0 end if
                                                                q @ 1 + qn @ 1 - fx-skip
                                                                with b bn in
                                                                    bn @ 3 >= if b @ 3 "r12" s= else 0 end if
                                                                        b @ 3 + bn @ 3 - fx-skip
                                                                        with c cl in
                                                                            cl @ 0 > if c @ c@ dup '+' == swap '-' == or else 0 end if
                                                                                pops c @ c@ '+' == !
                                                                                c @ 1 + cl @ 1 - fx-skip fx-num
                                                                                with v ea en vok in
                                                                                    vok @ if
                                                                                        ea @ en @ fx-skip
                                                                                        with d dn in
                                                                                            dn @ 0 > if d @ c@ ']' == else 0 end if
                                                                                                d @ 1 + dn @ 1 - fx-skip nip 0 == ok swap !
                                                                                                amount v @ !
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                        ok @ if
                                                            amount @ 8 % if 0 0 0 ret end
                                                            pops @ if cells cells @ amount @ 8 / - ! else cells cells @ amount @ 8 / + ! end
                                                            moves 1 !
                                                            1
                                                        else 0 end
                                                    end
                                                else 0 end
                                            end
                                        else 0 end
                                        not if
                                            r12 @ if
                                                ml @ 4 >= if m @ 4 "cmov" s= else 0 end
                                                m @ ml @ "mov" s= or m @ ml @ "lea" s= or m @ ml @ "xchg" s= or m @ ml @ "pop" s= or
                                                m @ ml @ "add" s= or m @ ml @ "sub" s= or m @ ml @ "inc" s= or m @ ml @ "dec" s= or
                                                m @ ml @ "and" s= or m @ ml @ "or" s= or m @ ml @ "xor" s= or
                                                if 0 0 0 ret end
                                            end
                                            nk @ if fx-line-buf cn @ cells @ need fx-asm-reads nk swap ! end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        jumps @ moves @ and if 0 0 0 ret end
        cells @ nk @ if need @ else -1 end 1
    end
end

# addr n cells need-addr -- flag: the line's [r12 +- N] operands read (the
# deepest kept at need), not known (0) when one is another address of r12
word fx-asm-reads
    with a n cells need in
        0
        with i in
            while i @ n @ < do
                a @ i @ + c@ '[' == if
                    i @ 1 +
                    with j in
                        while j @ n @ < if a @ j @ + c@ ']' != else 0 end do j j @ 1 + ! end
                        j @ n @ >= if 1 ret end
                        0
                        with uses in
                            i @
                            with r in
                                while r @ 3 + j @ <= do
                                    a @ r @ + 3 "r12" s= if
                                        r @ i @ == if 1 else a @ r @ + 1 - c@ dup alnum? swap '_' == or not end
                                        a @ r @ + 3 + c@ dup alnum? swap '_' == or not and if uses 1 ! end
                                    end
                                    r r @ 1 + !
                                end
                            end
                            uses @ if
                                a @ i @ + 1 + j @ i @ - 1 - fx-skip
                                with q qn in
                                    0 qn @ 3 >= if q @ 3 "r12" s= else 0 end
                                    with offset plain in
                                        plain @ if
                                            q @ 3 + qn @ 3 - fx-skip qn swap ! q swap !
                                            qn @ 0 > if q @ c@ dup '+' == swap '-' == or else 0 end if
                                                q @ c@ '-' == if -1 else 1 end
                                                with sign in
                                                    q @ 1 + qn @ 1 - fx-skip fx-num
                                                    with v ea en vok in
                                                        vok @ if
                                                            offset v @ sign @ * !
                                                            ea @ en @ fx-skip qn swap ! q swap !
                                                        else
                                                            plain 0 !
                                                        end
                                                    end
                                                end
                                            end
                                            plain plain @ qn @ 0 == and !
                                        end
                                        plain @ not offset @ 8 % 0 != or if 0 ret end
                                        offset @ 8 / 1 + cells @ -
                                        dup need @ @ > if need @ swap ! else drop end
                                    end
                                end
                            end
                        end
                        i j @ !
                    end
                end
                i i @ 1 + !
            end
        end
        1
    end
end

# op op -- flag: the same label (one of the compiler's, a number, or one
# named)
word fx-same-label
    with o p in
        o @ 16 + @ 0 == p @ 16 + @ 0 == and if o @ 8 + @ p @ 8 + @ == ret end
        o @ 16 + @ 0 == p @ 16 + @ 0 == or if 0 ret end
        o @ 8 + @ o @ 16 + @ p @ 8 + @ p @ 16 + @ s=
    end
end

# ops n i kind -- index+1: the op of that kind with the label (or loop) of
# op i (0: none)
word fx-find
    with ops n i k in
        ops @ i @ 48 * +
        with o in
            0
            with j in
                while j @ n @ < do
                    ops @ j @ 48 * +
                    with p in
                        p @ @ k @ == if o @ p @ fx-same-label else 0 end if j @ 1 + ret end
                    end
                    j j @ 1 + !
                end
            end
            0
        end
    end
end

# addr n -- e: the definition of a name, 0 when none
word fx-entry find-name end

# addr n -- kind net needs taint: the effect of the word named (taint: taken
# from a comment, a compile-time built-in's or one being followed)
word fx-effect-of
    with a n in
        a @ n @ fx-entry
        with e in
            e @ 0 == if
                a @ n @ fx-noret? if 2 0 -1 0 ret end
                a @ n @ ct-effect if
                    with i o in 1 o @ i @ - i @ 1 end ret
                end
                0 0 -1 0 ret
            end
            e @ 32 + @ 7 == if
                e @ 40 + @
                with sig in
                    sig @ 8 + @ sig @ @ 0 != if 1 else 0 end
                    with i o in 1 o @ i @ - i @ 0 end
                end
                ret
            end
            e @ fx-rec
            with r in
                r @ @ if r @ 8 + @ r @ 16 + @ r @ 24 + @ r @ 40 + @ r @ 32 + @ or ret end
                r @ 32 + @ if e @ fx-declared 1 ret end
                e @ 112 + @ 16 band if
                    e @ fx-varying? not if e @ 120 + @ str-text fx-asm-effect else 0 0 0 end
                    if
                        with net needs in
                            e @ net @ needs @ fx-compare
                            r @ 1 ! r @ 8 + 1 ! r @ 16 + net @ ! r @ 24 + needs @ !
                        end
                    else
                        drop drop
                        r @ 40 + 1 !
                        e @ fx-declared r @ 24 + swap ! r @ 16 + swap ! r @ 8 + swap ! r @ 1 !
                    end
                    r @ 8 + @ r @ 16 + @ r @ 24 + @ r @ 40 + @ ret
                end
                e @ lw-rec 40 + @ not if
                    # (a definition l2s does not log: its comment's)
                    e @ fx-declared 1 ret
                end
                r @ 32 + 1 !
                fx-td @ 8 * fx-taint + e @ 112 + @ 5 band 0 != !
                fx-td fx-td @ 1 + !
                e @ fx-follow
                r @ 32 + 0 !
                fx-td fx-td @ 1 - !
                with k net needs in
                    fx-td @ 8 * fx-taint + @ k @ 0 == or if r @ 40 + 1 ! end
                    k @ 0 == if e @ fx-declared else k @ net @ needs @ end
                    r @ 24 + swap ! r @ 16 + swap ! r @ 8 + swap ! r @ 1 !
                end
                r @ 8 + @ r @ 16 + @ r @ 24 + @ r @ 40 + @
            end
        end
    end
end

# ops pc -- text: where op pc is ("its end", "line N")
word fx-where
    with ops pc n in
        pc @ n @ >= if "its end" ret end
        ct-tb-n @
        with s in
            "line " tb-append ops @ pc @ 48 * + 24 + @ tb-dec
            s @ tb-take str-text
        end
    end
end

# cn at nk need --: a call reaching cn cells below the depth at (needs)
word fx-reach
    with cn at nk need in
        nk @ @ if
            cn @ 0 < if nk @ 0 ! ret end
            cn @ at @ - need @ @ > if need @ cn @ at @ - ! end
        end
    end
end

# dep pc exits nex --: a return at that depth (once each)
word fx-exit
    with dep pc ex nex in
        nex @ @
        with k in
            k @ for
                ex @ r@ 1 - 16 * + @ dep @ == if ret end
            end
            k @ 64 < if
                ex @ k @ 16 * + dep @ ! ex @ k @ 16 * + 8 + pc @ !
                nex @ k @ 1 + !
            end
        end
    end
end

# entry -- kind net needs: its paths followed (kind 0: given up, or a
# problem found)
word fx-follow
    dup lw-rec dup 16 + @ swap 24 + @ over - 48 / fx-follow-ops
end

# entry ops n -- kind net needs: the paths of the ops followed (entry 0: a
# match guard's, its problems not told)
word fx-follow-ops
    with e ops n in
        fx-sp @
        e @ if e @ 112 + @ 5 band 0 != else 0 end
        e @ if e @ fx-varying? else 0 end
        with base ct vary in
            # (the work's memory: targets, heads, seen, depths, the paths to
            # follow, list nodes, exits)
            base @
            base @ n @ 8 * +
            dup n @ 2 + + 7 + -8 band
            dup n @ 1 + + 7 + -8 band
            dup n @ 1 + 8 * +
            dup n @ 2 + 24 * +
            dup n @ 1 + 16 * +
            dup 64 16 * +
            with tgt heads seen sdep work nodes ex top in
                top @ 0x5e000000 >= if 0 0 -1 ret end
                fx-sp top @ !
                heads @ n @ 2 + 0 fill-bytes
                seen @ n @ 1 + 0 fill-bytes
                # (where each branch goes)
                0
                with i in
                    while i @ n @ < do
                        ops @ i @ 48 * + @
                        with k in
                            k @ 4 == k @ 5 == or if ops @ n @ i @ 6 fx-find
                            else k @ 7 == if ops @ n @ i @ 8 fx-find
                            else k @ 8 == if ops @ n @ i @ 7 fx-find
                            else 0 end end end
                            tgt @ i @ 8 * + swap !
                            k @ 7 == if heads @ i @ 1 + + 1 c! end
                            k @ 4 == k @ 5 == or if
                                tgt @ i @ 8 * + @
                                with t in
                                    t @ if t @ 1 - i @ <= else 0 end if heads @ t @ 1 - + 1 c! end
                                end
                            end
                        end
                        i i @ 1 + !
                    end
                end
                0 0 1 0 0 0 0 0
                with nw nex nk need note gave nn result in
                    work @ 0 ! work @ 8 + 0 ! work @ 16 + 0 ! nw 1 !
                    while nw @ 0 > gave @ not and do
                        nw nw @ 1 - !
                        work @ nw @ 24 * + dup @ over 8 + @ rot 16 + @
                        with pc depth lists in
                            begin
                                pc @ n @ >= if depth @ pc @ ex @ nex fx-exit break end
                                seen @ pc @ + c@ if
                                    sdep @ pc @ 8 * + @ depth @ != if
                                        heads @ pc @ + c@ vary @ or if gave 1 ! break end
                                        note @ 0 == if
                                            ct-tb-n @
                                            with s in
                                                "leaves the stack " tb-append sdep @ pc @ 8 * + @ tb-sdec " on one path and " tb-append
                                                depth @ tb-sdec " on another where they meet (" tb-append
                                                ops @ pc @ n @ fx-where tb-append ")" tb-append
                                                note s @ tb-take !
                                            end
                                        end
                                    end
                                    break
                                end
                                seen @ pc @ + 1 c!
                                sdep @ pc @ 8 * + depth @ !
                                ops @ pc @ 48 * +
                                with o in
                                    o @ @
                                    with k in
                                        k @ 1 == k @ 12 == or k @ 16 == or if depth depth @ 1 + ! pc pc @ 1 + ! continue end
                                        k @ 2 == if depth depth @ ct @ if 1 else 2 end + ! pc pc @ 1 + ! continue end
                                        k @ 13 == if
                                            nodes @ nn @ 16 * + dup depth @ ! 8 + lists @ !
                                            lists nodes @ nn @ 16 * + ! nn nn @ 1 + !
                                            pc pc @ 1 + ! continue
                                        end
                                        k @ 14 == if
                                            lists @ if depth lists @ @ 1 + ! lists lists @ 8 + @ ! end
                                            pc pc @ 1 + ! continue
                                        end
                                        k @ 3 == if
                                            o @ 8 + @ o @ 16 + @
                                            with a an in
                                                a @ c@ '`' == if depth depth @ 1 + ! pc pc @ 1 + ! continue end
                                                a @ an @ "jmp" s= if gave 1 ! break end
                                                a @ an @ fx-noret? if break end
                                                an @ 5 >= if a @ 5 "__wl_" s= else 0 end if
                                                    depth depth @ 1 + ! pc pc @ 1 + ! continue
                                                end
                                                an @ 7 >= if a @ 7 "__with_" s= else 0 end if pc pc @ 1 + ! continue end
                                                a @ an @ "syscall" s= if
                                                    pc @ 1 >= if o @ 48 - else 0 end pc @ 2 >= if o @ 96 - else 0 end 0 0
                                                    with b1 b2 known argc in
                                                        pc @ 3 >= if
                                                            b1 @ @ 3 == if b1 @ 8 + @ b1 @ 16 + @ "___linux_swap" s= else 0 end
                                                            b2 @ @ 1 == and
                                                        else 0 end
                                                        if
                                                            argc b2 @ 8 + @ ! known 1 !
                                                        else pc @ 2 >= if b1 @ @ dup 1 == swap 2 == or b2 @ @ 1 == and else 0 end if
                                                            argc b2 @ 8 + @ ! known 1 !
                                                        end end
                                                        known @ not if gave 1 ! break end
                                                        argc @ 2 + depth @ nk need fx-reach
                                                        depth depth @ argc @ 1 + - !
                                                    end
                                                    pc pc @ 1 + ! continue
                                                end
                                                a @ an @ fx-entry
                                                with ce in
                                                    ce @ if ce @ 32 + @ 7 == else 0 end if ce @ 40 + @ 16 + @ else 0 end
                                                end
                                                if
                                                    pc @ 1 >= if o @ 48 - else 0 end
                                                    with b1 in
                                                        b1 @ if b1 @ @ 1 == else 0 end not if gave 1 ! break end
                                                        a @ an @ fx-effect-of drop
                                                        with ek enet eneeds in
                                                            eneeds @ b1 @ 8 + @ + 1 +
                                                            with takes in
                                                                takes @ depth @ nk need fx-reach
                                                                depth depth @ enet @ + eneeds @ + takes @ - !
                                                            end
                                                        end
                                                    end
                                                    pc pc @ 1 + ! continue
                                                end
                                                a @ an @ fx-effect-of
                                                with ek enet eneeds etaint in
                                                    ek @ 0 == if gave 1 ! break end
                                                    etaint @ if fx-td @ 1 - 8 * fx-taint + 1 ! end
                                                    ek @ 2 == if break end
                                                    eneeds @ depth @ nk need fx-reach
                                                    depth depth @ enet @ + !
                                                end
                                                pc pc @ 1 + ! continue
                                            end
                                        end
                                        k @ 4 == if
                                            1 depth @ nk need fx-reach
                                            depth depth @ 1 - !
                                            tgt @ pc @ 8 * + @
                                            pc @ if o @ 48 - @ 1 == else 0 end
                                            with t cst in
                                                cst @ if o @ 48 - 8 + @ 0 != else 0 end if
                                                    pc pc @ 1 + !
                                                else cst @ if
                                                    t @ 0 == if gave 1 ! break end
                                                    pc t @ 1 - !
                                                else
                                                    t @ if
                                                        work @ nw @ 24 * + dup t @ 1 - ! dup 8 + depth @ ! 16 + lists @ !
                                                        nw nw @ 1 + !
                                                    end
                                                    pc pc @ 1 + !
                                                end end
                                            end
                                            continue
                                        end
                                        k @ 7 == k @ 8 == or if
                                            k @ 7 == if 1 depth @ nk need fx-reach depth depth @ 1 - ! end
                                            tgt @ pc @ 8 * + @
                                            with t in
                                                t @ if
                                                    work @ nw @ 24 * + dup t @ ! dup 8 + depth @ ! 16 + lists @ !
                                                    nw nw @ 1 + !
                                                end
                                            end
                                            pc pc @ 1 + ! continue
                                        end
                                        k @ 5 == if
                                            tgt @ pc @ 8 * + @
                                            with t in
                                                t @ 0 == if gave 1 ! break end
                                                pc t @ 1 - !
                                            end
                                            continue
                                        end
                                        k @ 9 == if depth @ pc @ ex @ nex fx-exit break end
                                        k @ 10 == if
                                            ct @ not e @ 0 != and o @ 8 + @ 0 != and if e @ o @ 8 + @ fx-guards end
                                        end
                                        k @ 10 == k @ 11 == or if gave 1 ! break end
                                        pc pc @ 1 + !
                                    end
                                end
                            again
                        end
                    end
                    fx-sp base @ !
                    gave @ if 0 0 -1 ret end
                    note @ 0 == nex @ 1 > and vary @ not and if
                        # (sorted by depth)
                        1
                        with i in
                            while i @ nex @ < do
                                i @
                                with j in
                                    while j @ 0 > if ex @ j @ 1 - 16 * + @ ex @ j @ 16 * + @ > else 0 end do
                                        ex @ j @ 16 * + ex @ j @ 1 - 16 * +
                                        with x y in
                                            x @ @ x @ 8 + @ y @ @ y @ 8 + @
                                            with xd xp yd yp in
                                                x @ yd @ ! x @ 8 + yp @ ! y @ xd @ ! y @ 8 + xp @ !
                                            end
                                        end
                                        j j @ 1 - !
                                    end
                                end
                                i i @ 1 + !
                            end
                        end
                        ct-tb-n @
                        with s in
                            "returns with different stack effects: " tb-append
                            0
                            with i in
                                while i @ nex @ < do
                                    i @ if ", " tb-append end
                                    ex @ i @ 16 * + @ tb-sdec " (at " tb-append
                                    ops @ ex @ i @ 16 * + 8 + @ n @ fx-where tb-append ")" tb-append
                                    i i @ 1 + !
                                end
                            end
                            note s @ tb-take !
                        end
                    end
                    note @ if e @ if e @ note @ fx-problem end 0 0 -1 ret end
                    nex @ 0 == if 2 0 -1 ret end
                    nex @ 1 == if
                        e @ if e @ ex @ @ nk @ if need @ else -1 end fx-compare end
                        1 ex @ @ nk @ if need @ else -1 end ret
                    end
                    0 0 -1
                end
            end
        end
    end
end

# entry match --: a runtime match's when guards: each gets a copy of the
# value (one cell, two for a string) and must leave one flag
word fx-guards
    with e m in
        m @ @ 2 == if 2 else 1 end
        with cells in
            m @ 8 + @
            with g in
                while g @ do
                    g @ 8 + @ g @ 16 + @
                    with gs ge in
                        ge @ gs @ > if
                            0 lg-buf gs @ + ge @ gs @ - 48 / fx-follow-ops
                            with k net needs in
                                k @ 1 == net @ 1 cells @ - != and if
                                    ct-tb-n @
                                    with s in
                                        "has a match guard (line " tb-append lg-buf gs @ + 24 + @ tb-dec
                                        ") that changes the stack by " tb-append net @ tb-sdec
                                        ": it gets a copy of the value (" tb-append cells @ tb-dec
                                        cells @ 1 != if " cells" else " cell" end tb-append
                                        ") and must leave one flag (a change of " tb-append 1 cells @ - tb-sdec ")" tb-append
                                        e @ s @ tb-take fx-problem
                                    end
                                end
                            end
                        end
                    end
                    g g @ @ !
                end
            end
        end
    end
end

# addr n --: a notice beginning "warning: " (a newline after), on stderr
# or as a record
word fx-notice
    with a n in
        opt-dfmt @ if
            "warning" a @ 9 + n @ 10 - notice-record
        else
            2 a @ n @ write-all
        end
    end
end

# --: the check, on the definitions selected, in the order they were
# made; its problems told, in the order of their names
word fx-analyse
    opt-nofx @ if ret end
    fx-sp fx-scr ! fx-td 0 !
    fx-tab nwords @ 64 * 0 fill-bytes
    0
    with i in
        while i @ nwords @ < do
            i @ 128 * dict +
            with e in
                e @ 96 + @ 0 == if
                    e @ @ e @ 8 + @ find-name e @ == if
                        e @ lw-rec 40 + @ e @ 112 + @ 16 band or if
                            e @ @ e @ 8 + @ fx-effect-of drop drop drop drop
                        end
                    end
                end
            end
            i i @ 1 + !
        end
    end
    "warning: stack effect: word '" 48 fx-report
end

# ---- The return stack check (--check-rstack) -------------------------------
# As l2c's: each word's return stack depth followed on its ops (>r, r>,
# rdrop, for counters, with frames, and the words it calls, each with its
# own net effect); a word must return with the depth it started with on
# every path.  A word that uses jmp, or calls one whose effect is not known
# (a stack switch), is not checked.  Its records are fx-tab's (computed,
# effect, being followed, note), before the stack effect check uses them.

# addr n -- cells: the return stack cells an :asm body pushes, moving r13
# only by add or sub of constants (-1000000000: not known)
word rs-asm-effect
    0
    with p left cells in
        while left @ 0 > do
            0
            with ln in
                while ln @ left @ < if p @ ln @ + c@ '\n' != else 0 end do ln ln @ 1 + ! end
                ln @ 511 min
                with cn in
                    cn @ for
                        p @ cn @ r@ - + c@ dup 'A' >= over 'Z' <= and if 32 + end
                        fx-line-buf cn @ r@ - + swap c!
                    end
                    ln @ left @ < if ln ln @ 1 + ! end
                    p p @ ln @ + ! left left @ ln @ - !
                    fx-line-buf cn @ fx-skip
                    with a an in
                        0
                        with ml in
                            while ml @ an @ < if a @ ml @ + c@ dup ' ' != swap '\t' != and else 0 end do ml ml @ 1 + ! end
                            a @ ml @ + an @ ml @ - fx-skip
                            with b bn in
                                bn @ 3 >= if b @ 3 "r13" s= else 0 end
                                if bn @ 3 == if 1 else b @ 3 + c@ alnum? not end else 0 end
                                if
                                    b @ 3 + bn @ 3 - fx-skip
                                    with c cl in
                                        cl @ 0 > if c @ c@ ',' == else 0 end if
                                            ml @ 3 == if a @ 3 "mov" s= a @ 3 "lea" s= or a @ 3 "pop" s= or else 0 end
                                            ml @ 4 == if a @ 4 "xchg" s= else 0 end or
                                            ml @ 4 >= if a @ 4 "cmov" s= else 0 end or
                                            if -1000000000 ret end
                                            ml @ 3 == if a @ 3 "add" s= a @ 3 "sub" s= or else 0 end if
                                                c @ 1 + cl @ 1 - fx-skip fx-num
                                                with v ea en ok in
                                                    ok @ if
                                                        ea @ en @ fx-skip
                                                        with d dn in
                                                            dn @ 0 == if 1 else d @ c@ ';' == end
                                                        end
                                                        if
                                                            v @ 8 % if -1000000000 ret end
                                                            a @ c@ 's' == if cells cells @ v @ 8 / + ! else cells cells @ v @ 8 / - ! end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        cells @
    end
end

# addr n -- cells: a word's net return stack effect (-1000000000 not known,
# -999999999 it does not return)
word rs-effect-of
    with a n in
        a @ n @ fx-entry
        with e in
            e @ 0 == if
                a @ n @ ct-builtin-id 0 != a @ n @ "CT" s= or if 0 else -1000000000 end ret
            end
            e @ 32 + @ 7 == if 0 ret end
            e @ fx-rec
            with r in
                r @ @ if r @ 8 + @ ret end
                r @ 16 + @ if 0 ret end
                e @ 112 + @ 16 band if
                    e @ 120 + @ str-text rs-asm-effect
                else
                    e @ lw-rec 40 + @ if
                        r @ 16 + 1 !
                        e @ rs-follow
                        r @ 16 + 0 !
                    else 0 end
                end
                r @ 8 + over ! r @ 1 !
            end
        end
    end
end

# entry -- cells: its paths followed
word rs-follow
    dup lw-rec
    with e lr in
        lr @ 16 + @ lr @ 24 + @ over - 48 /
        fx-sp @
        with ops n base in
            base @
            base @ n @ 8 * +
            dup n @ 2 + + 7 + -8 band
            dup n @ 1 + + 7 + -8 band
            dup n @ 1 + 8 * +
            dup n @ 2 + 2 * 24 * +
            dup n @ 1 + 16 * +
            dup 64 16 * +
            with tgt heads seen sdep work nodes ex top in
                top @ 0x5e000000 >= if 0 ret end
                fx-sp top @ !
                heads @ n @ 2 + 0 fill-bytes
                seen @ n @ 1 + 0 fill-bytes
                0
                with i in
                    while i @ n @ < do
                        ops @ i @ 48 * + @
                        with k in
                            k @ 4 == k @ 5 == or if ops @ n @ i @ 6 fx-find
                            else k @ 7 == if ops @ n @ i @ 8 fx-find
                            else k @ 8 == if ops @ n @ i @ 7 fx-find
                            else 0 end end end
                            tgt @ i @ 8 * + swap !
                            k @ 7 == if heads @ i @ 1 + + 1 c! end
                            k @ 4 == k @ 5 == or if
                                tgt @ i @ 8 * + @
                                with t in
                                    t @ if t @ 1 - i @ <= else 0 end if heads @ t @ 1 - + 1 c! end
                                end
                            end
                        end
                        i i @ 1 + !
                    end
                end
                0 0 0 0 0 0
                with nw nex note result done nn in
                    work @ 0 ! work @ 8 + 0 ! work @ 16 + 0 ! nw 1 !
                    while nw @ 0 > done @ not and do
                        nw nw @ 1 - !
                        work @ nw @ 24 * + dup @ over 8 + @ rot 16 + @
                        with pc depth frames in
                            begin
                                pc @ n @ >= if depth @ pc @ ex @ nex fx-exit break end
                                seen @ pc @ + c@ if
                                    sdep @ pc @ 8 * + @ depth @ != if
                                        heads @ pc @ + c@ if result 0 ! done 1 ! note 0 ! break end
                                        note @ 0 == if
                                            ct-tb-n @
                                            with s in
                                                "two paths reach op " tb-append pc @ tb-dec " with return stack depths " tb-append
                                                sdep @ pc @ 8 * + @ tb-dec " and " tb-append depth @ tb-dec
                                                " (a loop or branch pushes or pops without undoing it)" tb-append
                                                note s @ tb-take !
                                            end
                                        end
                                    end
                                    break
                                end
                                seen @ pc @ + 1 c!
                                sdep @ pc @ 8 * + depth @ !
                                ops @ pc @ 48 * +
                                with o in
                                    o @ @
                                    with k in
                                        k @ 3 == if
                                            o @ 8 + @ o @ 16 + @
                                            with a an in
                                                a @ c@ '`' == if pc pc @ 1 + ! continue end
                                                a @ an @ "jmp" s= if result -1000000000 ! done 1 ! break end
                                                a @ an @ "exit" s= a @ an @ "ct-parser-error" s= or a @ an @ "ct-parser-error-at" s= or
                                                a @ an @ "ct-diagnostic-raise" s= or a @ an @ "ct-recovery-jump" s= or if break end
                                                an @ 13 > if a @ 13 "__with_enter_" s= else 0 end if
                                                    a @ 13 + an @ 13 - fx-num drop drop drop
                                                    with cells in
                                                        nodes @ nn @ 16 * + dup depth @ ! 8 + frames @ !
                                                        frames nodes @ nn @ 16 * + ! nn nn @ 1 + !
                                                        depth depth @ cells @ + 1 + !
                                                    end
                                                    pc pc @ 1 + ! continue
                                                end
                                                a @ an @ "__with_leave" s= if
                                                    frames @ if depth frames @ @ ! frames frames @ 8 + @ ! end
                                                    pc pc @ 1 + ! continue
                                                end
                                                an @ 5 >= if a @ 5 "__wl_" s= else 0 end if pc pc @ 1 + ! continue end
                                                a @ an @ rs-effect-of
                                                with ef in
                                                    ef @ -1000000000 == if result ef @ ! done 1 ! break end
                                                    ef @ -999999999 == if break end
                                                    depth depth @ ef @ + !
                                                end
                                                pc pc @ 1 + ! continue
                                            end
                                        end
                                        k @ 7 == k @ 8 == or if
                                            tgt @ pc @ 8 * + @
                                            with t in
                                                t @ if
                                                    work @ nw @ 24 * + dup t @ ! dup 8 + depth @ ! 16 + frames @ !
                                                    nw nw @ 1 + !
                                                end
                                            end
                                            k @ 7 == if depth depth @ 1 + ! else depth depth @ 1 - ! end
                                            pc pc @ 1 + ! continue
                                        end
                                        k @ 15 == if depth depth @ 1 - ! pc pc @ 1 + ! continue end
                                        k @ 4 == if
                                            tgt @ pc @ 8 * + @
                                            with t in
                                                t @ if
                                                    work @ nw @ 24 * + dup t @ 1 - ! dup 8 + depth @ ! 16 + frames @ !
                                                    nw nw @ 1 + !
                                                end
                                            end
                                            pc pc @ 1 + ! continue
                                        end
                                        k @ 5 == if
                                            tgt @ pc @ 8 * + @
                                            with t in
                                                t @ 0 == if result -1000000000 ! done 1 ! break end
                                                pc t @ 1 - !
                                            end
                                            continue
                                        end
                                        k @ 9 == if depth @ pc @ ex @ nex fx-exit break end
                                        pc pc @ 1 + !
                                    end
                                end
                            again
                        end
                    end
                    fx-sp base @ !
                    done @ if result @ ret end
                    e @ @ e @ 8 + @
                    with na nl in
                        na @ nl @ ">r" s= na @ nl @ "r>" s= or na @ nl @ "r@" s= or na @ nl @ "rdrop" s= or
                        na @ nl @ "rswap" s= or na @ nl @ "rpick" s= or na @ nl @ "2>r" s= or na @ nl @ "2r>" s= or
                        na @ nl @ "2rdrop" s= or na @ nl @ "rover" s= or
                    end
                    with rword in
                        note @ 0 == nex @ 1 > and if
                            1
                            with i in
                                while i @ nex @ < do
                                    i @
                                    with j in
                                        while j @ 0 > if ex @ j @ 1 - 16 * + @ ex @ j @ 16 * + @ > else 0 end do
                                            ex @ j @ 16 * + ex @ j @ 1 - 16 * +
                                            with x y in
                                                x @ @ x @ 8 + @ y @ @ y @ 8 + @
                                                with xd xp yd yp in
                                                    x @ yd @ ! x @ 8 + yp @ ! y @ xd @ ! y @ 8 + xp @ !
                                                end
                                            end
                                            j j @ 1 - !
                                        end
                                    end
                                    i i @ 1 + !
                                end
                            end
                            ct-tb-n @
                            with s in
                                "returns with different return stack depths on different paths: " tb-append
                                0
                                with i in
                                    while i @ nex @ < do
                                        i @ if ", " tb-append end
                                        ex @ i @ 16 * + @ tb-sdec " cells" tb-append
                                        ex @ i @ 16 * + 8 + @ n @ < if " (at a ret)" else " (at its end)" end tb-append
                                        i i @ 1 + !
                                    end
                                end
                                note s @ tb-take !
                            end
                        else note @ 0 == nex @ 1 == and ex @ @ 0 != and rword @ not and if
                            ct-tb-n @
                            with s in
                                ex @ @ 0 > if
                                    "leaves " tb-append ex @ @ tb-dec " extra cells on the return stack" tb-append
                                else
                                    "removes " tb-append 0 ex @ @ - tb-dec " cells of its caller's from the return stack" tb-append
                                end
                                note s @ tb-take !
                            end
                        end end
                    end
                    note @ if e @ fx-rec 24 + note @ ! 0 ret end
                    nex @ 0 == if -999999999 ret end
                    ex @ @
                    1
                    with m i in
                        while i @ nex @ < do
                            ex @ i @ 16 * + @ m @ < if m ex @ i @ 16 * + @ ! end
                            i i @ 1 + !
                        end
                        m @
                    end
                end
            end
        end
    end
end

# --: the check (--check-rstack), on the definitions selected, its problems
# told in the order of their names
word rstack-check
    opt-rs @ not if ret end
    fx-sp fx-scr !
    fx-tab nwords @ 64 * 0 fill-bytes
    0
    with i in
        while i @ nwords @ < do
            i @ 128 * dict +
            with e in
                e @ 96 + @ 0 == if
                    e @ @ e @ 8 + @ find-name e @ == if
                        e @ lw-rec 40 + @ e @ 112 + @ 16 band not and if
                            e @ @ e @ 8 + @ rs-effect-of drop
                        end
                    end
                end
            end
            i i @ 1 + !
        end
    end
    "warning: return stack: word '" 24 fx-report
end

# prefix-addr prefix-n note-offset --: the definitions with a note (at that
# offset of their fx-tab record), in the order of their names, each
# "PREFIXNAME' NOTE"
word fx-report
    with pa pn off in
        0
        with last in
            begin
                0
                with best in
                    0
                    with i in
                        while i @ nwords @ < do
                            i @ 128 * dict +
                            with e in
                                e @ fx-rec off @ + @ if
                                    last @ if e @ @ e @ 8 + @ last @ @ last @ 8 + @ s< not
                                        e @ @ e @ 8 + @ last @ @ last @ 8 + @ s= not and else 1 end
                                    best @ if e @ @ e @ 8 + @ best @ @ best @ 8 + @ s< else 1 end and if
                                        best e @ !
                                    end
                                end
                            end
                            i i @ 1 + !
                        end
                    end
                    best @ 0 == if break end
                    ct-tb-n @
                    with s in
                        pa @ pn @ tb-append best @ @ best @ 8 + @ tb-append "' " tb-append
                        best @ fx-rec off @ + @ str-text tb-append "\n" tb-append
                        s @ tb-take str-text fx-notice
                    end
                    last best @ !
                end
            again
        end
    end
end

# ---- The call-site checks ----------------------------------------------------
# As l2c's, after the stack effect check: underflowing calls in the runtime
# words main reaches (a string literal is two cells), from main's empty
# stack or the inputs a comment lists, with each callee's effect from the
# stack built-ins, a declared effect, the effect the check found from its
# code alone, or its comment; and C functions given too few arguments.  A
# declared effect's outputs are checked at the end.  Warnings on stdout
# ("[stack-check] warning: ...", "[extern-type-check] warning: ...").

inline word opt-noext 0x20000c00 end    # --no-extern-type-check, --fast-build

# addr n -- in out flag: a stack built-in's effect
word builtin-effect
    with a n in
        a @ n @ "dup" s= if 1 2 1 ret end a @ n @ "drop" s= if 1 0 1 ret end
        a @ n @ "swap" s= if 2 2 1 ret end a @ n @ "over" s= if 2 3 1 ret end
        a @ n @ "rot" s= if 3 3 1 ret end a @ n @ "nip" s= if 2 1 1 ret end
        a @ n @ "tuck" s= if 2 3 1 ret end
        a @ n @ "not" s= a @ n @ "neg" s= or a @ n @ "@" s= or a @ n @ "@8" s= or
        a @ n @ "@16" s= or a @ n @ "@32" s= or if 1 1 1 ret end
        a @ n @ "!" s= a @ n @ "!8" s= or a @ n @ "!16" s= or a @ n @ "!32" s= or if 2 0 1 ret end
        a @ n @ "+" s= a @ n @ "-" s= or a @ n @ "*" s= or a @ n @ "/" s= or a @ n @ "mod" s= or
        a @ n @ "=" s= or a @ n @ "!=" s= or a @ n @ "<" s= or a @ n @ ">" s= or a @ n @ "<=" s= or
        a @ n @ ">=" s= or a @ n @ "and" s= or a @ n @ "or" s= or a @ n @ "xor" s= or
        a @ n @ "shl" s= or a @ n @ "shr" s= or if 2 1 1 ret end
        0 0 0
    end
end

# entry -- flag: an extern given a C declaration (NAME(...))
word extern-c?
    lw-rec @
    with p in
        p @ 0 == if 0 ret end
        while p @ c@ '(' != if p @ c@ '\n' != p @ c@ 0 != and else 0 end do p p @ 1 + ! end
        p @ c@ '(' ==
    end
end

# entry -- in out flag: the effect a call of the word is checked with
word callee-effect
    with e in
        e @ @ e @ 8 + @ builtin-effect dup if ret end drop drop drop
        e @ 32 + @ 7 == if 0 0 0 ret end
        e @ fx-decl
        fd-x @ if fd-in @ fd-out @ 1 ret end
        e @ fx-rec
        with r in
            opt-nofx @ not r @ @ 0 != and r @ 8 + @ 1 == and r @ 40 + @ 0 == and if
                r @ 24 + @ 0 max r @ 16 + @ 0 swap - max
                dup r @ 16 + @ + 1 ret
            end
        end
        e @ 112 + @ 5 band 0 == fd-hi @ fd-ho @ and and if fd-in @ fd-out @ 1 ret end
        0 0 0
    end
end

# n -- addr n: "s" unless n is 1
word plural-s 1 != if "s" else "" end end

# --: the check
word call-sites
    opt-nofx @ opt-noext @ and if ret end
    mark-reached
    ct-tb-n @ 0
    with sx nx in
        # (the extern issues first: their text from sx, the stack's after)
        0
        with pass in
            while pass @ 2 < do
                0
                with i in
                    while i @ nwords @ < do
                        i @ 128 * dict +
                        with e in
                            e @ 96 + @ 0 == if e @ @ e @ 8 + @ find-name e @ == else 0 end
                            if e @ lw-rec 40 + @ e @ 112 + @ 4 band 0 == and reached i @ + c@ 0 != and else 0 end
                            if e @ pass @ call-sites-of end
                        end
                        i i @ 1 + !
                    end
                end
                pass pass @ 1 + !
            end
        end
        ct-tb-n @ sx @ > if
            1 ct-tb sx @ + ct-tb-n @ sx @ - write-all
        end
        ct-tb-n sx @ !
    end
end

# entry pass --: the issues of one definition (pass 0 its extern calls',
# 1 the stack's), appended to ct-tb
word call-sites-of
    over fx-decl
    with e pass in
        fd-hi @ if fd-in @ else e @ @ e @ 8 + @ "main" s= if 0 else -1 end end
        fd-x @ fd-ho @ and fd-out @
    with known declared dout in
        e @ lw-rec dup 16 + @ swap 24 + @
        fx-scr 1 known @ 0 max
        with p q lst dk d in
            while p @ q @ < do
                p @ @
                with k in
                    k @ 13 == if
                        lst @ dk @ ! lst @ 8 + d @ ! lst lst @ 16 + !
                    else k @ 14 == if
                        lst @ fx-scr > if
                            lst lst @ 16 - !
                            lst @ @ dk @ and if d lst @ 8 + @ 1 + ! else dk 0 ! end
                        else
                            dk 0 !
                        end
                    else dk @ if
                        k @ 1 == k @ 12 == or k @ 16 == or if d d @ 1 + ! end
                        k @ 2 == if d d @ 2 + ! end
                        k @ 10 == k @ 4 == or k @ 5 == or k @ 6 == or k @ 7 == or k @ 8 == or if dk 0 ! end
                        k @ 3 == if
                            p @ 8 + @ p @ 16 + @
                            with a n in
                                a @ c@ '`' == if
                                    d d @ 1 + !
                                else
                                    a @ n @ find-name
                                    with ce in
                                        ce @ 0 == if
                                            dk 0 !
                                        else ce @ 32 + @ 7 == if ce @ extern-c? else 0 end if
                                            ce @ 40 + @
                                            with sig in
                                                sig @ 8 + @ sig @ @ 0 != if 1 else 0 end
                                                with ci co in
                                                    known @ 0 >= d @ ci @ < and pass @ 0 == and opt-noext @ not and if
                                                        "[extern-type-check] warning: in '" tb-append e @ @ e @ 8 + @ tb-append
                                                        "': extern '" tb-append a @ n @ tb-append "' expects " tb-append
                                                        ci @ tb-dec " argument" tb-append ci @ plural-s tb-append
                                                        ", but only " tb-append d @ tb-dec " value" tb-append d @ plural-s tb-append
                                                        " on the stack\n" tb-append
                                                    end
                                                    d d @ co @ + ci @ - !
                                                end
                                            end
                                        else
                                            ce @ callee-effect
                                            with ci co ok in
                                                ok @ if
                                                    known @ 0 >= d @ ci @ < and if
                                                        pass @ 1 == opt-nofx @ not and if
                                                            "[stack-check] warning: in '" tb-append e @ @ e @ 8 + @ tb-append
                                                            "': '" tb-append a @ n @ tb-append "' needs " tb-append ci @ tb-dec
                                                            " value" tb-append ci @ plural-s tb-append ", but only " tb-append
                                                            d @ tb-dec " on the stack\n" tb-append
                                                        end
                                                        dk 0 !
                                                    else
                                                        d d @ co @ + ci @ - !
                                                    end
                                                else
                                                    dk 0 !
                                                end
                                            end
                                        end end
                                    end
                                end
                            end
                        end
                    end end end
                end
                p p @ 48 + !
            end
            pass @ 1 == opt-nofx @ not and declared @ and dk @ and known @ 0 >= and d @ dout @ != and if
                "[stack-check] warning: '" tb-append e @ @ e @ 8 + @ tb-append "' declares " tb-append dout @ tb-dec
                " output" tb-append dout @ plural-s tb-append " but leaves " tb-append d @ tb-dec "\n" tb-append
            end
        end
    end
    end
end

# BEGIN GENERATED CT EFFECTS (tools/gen_diag_codes.py)
# -- addr n: the compile-time built-ins' effects, a line "NAME IN OUT" each
word ct-effects
    "CT 0 1\nct-control-add-close-op 3 1\nct-control-depth 0 1\nct-control-frame-new 1 1\nct-control-get 2 2\nct-control-get? 2 1\nct-control-peek 0 1\nct-control-pop 0 1\nct-control-push 1 0\nct-control-register-override 1 0\nct-control-set 3 1\nct-control-unregister-override 1 0\nct-definition-asm 1 2\nct-definition-asm-by-name 1 2\nct-definition-body 1 2\nct-definition-body-by-name 1 2\nct-definition-candidates 1 1\nct-definition-clone 2 2\nct-definition-clone-by-name 2 2\nct-definition-effect 1 3\nct-definition-exists? 1 1\nct-definition-get 1 2\nct-definition-get-by-name 1 2\nct-definition-list-names 0 1\nct-definition-list-names-prefix 1 1\nct-definition-predeclare-all 0 0\nct-definition-prefer-l2 1 1\nct-definition-prefer-l2-by-name 1 1\nct-definition-register-source 1 1\nct-definition-rename 2 1\nct-definition-rename-by-name 2 1\nct-definition-set-asm 2 1\nct-definition-set-asm-by-name 2 1\nct-definition-set-body 2 1\nct-definition-set-body-by-name 2 1\nct-definition-set-effect 3 1\nct-definition-set-flags 2 1\nct-definition-set-flags-by-name 2 1\nct-definition-set-priority 2 1\nct-definition-set-priority-by-name 2 1\nct-definition-source 1 2\nct-definition-source-by-name 1 2\nct-definition-unregister 1 1\nct-definition-unregister-by-name 1 1\nct-diagnostic-list 0 1\nct-diagnostic-note 1 0\nct-diagnostic-warning 1 0\nct-event-emit 2 1\nct-event-emit-object 1 1\nct-event-enabled? 0 1\nct-event-set-enabled 1 1\nct-event-stream-enabled? 0 1\nct-event-stream-set-enabled 1 1\nct-event-subscribe 3 1\nct-event-unsubscribe 1 1\nct-expansion-get-depth-limit 0 1\nct-expansion-set-depth-limit 1 0\nct-label-new 1 1\nct-lang-activate 1 1\nct-lang-active? 1 1\nct-lang-add-grammar-rewrite-named 4 1\nct-lang-add-reader-rewrite-named 4 1\nct-lang-add-token-hook 2 1\nct-lang-create 1 1\nct-lang-deactivate 1 1\nct-lang-exists? 1 1\nct-lang-get-meta 1 2\nct-lang-get-resource-priority 2 2\nct-lang-list 0 1\nct-lang-list-active 0 1\nct-lang-register-macro 2 1\nct-lang-register-word 2 1\nct-lang-remove 1 1\nct-lang-remove-token-hook 1 1\nct-lang-set-meta 2 1\nct-lang-set-resource-priority 3 1\nct-lang-set-token-hook-enabled 2 1\nct-lang-set-token-hook-priority 2 1\nct-lang-status 1 2\nct-lang-unregister-resource 2 1\nct-macro-context 0 1\nct-macro-get 1 2\nct-macro-get-by-name 1 2\nct-macro-set 2 1\nct-macro-set-by-name 2 1\nct-op-emit 2 0\nct-output-append-bss 1 0\nct-output-append-data 1 0\nct-output-append-text-preamble 1 0\nct-output-clear-bss 0 0\nct-output-clear-data 0 0\nct-output-clear-text-preamble 0 0\nct-output-set-bss 1 0\nct-output-set-data 1 0\nct-output-set-text-preamble 1 0\nct-parser-checkpoint 0 1\nct-parser-clear-token-hook 0 0\nct-parser-collect-balanced 2 2\nct-parser-collect-until 1 2\nct-parser-consume 0 1\nct-parser-current 0 1\nct-parser-eof? 0 1\nct-parser-expected 1 2\nct-parser-get-pos 0 1\nct-parser-inject 1 0\nct-parser-last-line 0 1\nct-parser-peek 1 1\nct-parser-register-block-opener 1 0\nct-parser-remaining 0 1\nct-parser-restore 1 1\nct-parser-session-begin 0 1\nct-parser-session-commit 1 1\nct-parser-session-rollback 1 1\nct-parser-set-pos 1 1\nct-parser-set-token-hook 1 0\nct-parser-slice 2 1\nct-parser-tail 0 1\nct-parser-unregister-block-opener 1 0\nct-recovery-get-restore-point 1 1\nct-recovery-get-retry-limit 0 1\nct-recovery-jump 1 0\nct-recovery-list-restore-points 0 1\nct-recovery-resume 0 1\nct-recovery-set-retry-limit 1 1\nct-rewrite-add-grammar 2 1\nct-rewrite-add-grammar-named 3 1\nct-rewrite-add-reader 2 1\nct-rewrite-add-reader-named 3 1\nct-rewrite-clear-grammar 0 1\nct-rewrite-clear-loop-reports 0 1\nct-rewrite-clear-reader 0 1\nct-rewrite-dry-run 3 2\nct-rewrite-get-loop-reports 0 1\nct-rewrite-get-max-steps 0 1\nct-rewrite-list-active-pipelines 1 1\nct-rewrite-list-grammar 0 1\nct-rewrite-list-reader 0 1\nct-rewrite-loop-detection? 0 1\nct-rewrite-remove 1 1\nct-rewrite-rule-get-enabled 1 2\nct-rewrite-rule-get-guard 1 2\nct-rewrite-rule-get-pipeline 1 2\nct-rewrite-rule-get-priority 1 2\nct-rewrite-rule-set-enabled 2 1\nct-rewrite-rule-set-guard 2 1\nct-rewrite-rule-set-pipeline 2 1\nct-rewrite-rule-set-priority 2 1\nct-rewrite-run-on-list 2 2\nct-rewrite-scope-pop 0 1\nct-rewrite-scope-push 0 1\nct-rewrite-set-loop-detection 1 0\nct-rewrite-set-max-steps 1 0\nct-rewrite-set-pipeline-active 3 0\nct-rng-int 1 1\nct-rng-range 2 1\nct-rng-seed 1 0\nct-tokenizer-get-config 0 1\nct-tokenizer-run 2 1\nct-tokenizer-set-config 1 0\ndiagnostic-category 1 1\ndiagnostic-code 1 1\ndiagnostic-message 1 1\ndiagnostic-new 7 1\ndiagnostic-phase 1 1\ndiagnostic-primary 1 1\ndiagnostic-related 1 1\ndiagnostic-severity 1 1\nemit 1 0\neval 1 0\neval_program 2 1\nevent-name 1 1\nevent-new 1 1\nevent-payload 1 1\nevent-payload-get 2 2\nevent-payload-set 3 1\nevent-timestamp 1 2\nexpansion-frame-call-site 1 1\nexpansion-frame-definition-origin 1 1\nexpansion-frame-kind 1 1\nexpansion-frame-name 1 1\ngensym 1 1\ni 0 1\nidentifier? 1 1\nint>string 1 1\nlexeme 1 1\nlist-append 2 1\nlist-clear 1 1\nlist-clone 1 1\nlist-contains? 2 1\nlist-deep-clone 1 1\nlist-empty? 1 1\nlist-extend 2 1\nlist-find 2 2\nlist-get 2 1\nlist-insert 3 1\nlist-last 1 1\nlist-length 1 1\nlist-new 0 1\nlist-peek-front 1 1\nlist-pop 1 3\nlist-pop-front 1 3\nlist-push-front 2 1\nlist-remove 2 2\nlist-reverse 1 1\nlist-set 3 1\nlist-slice 3 1\nlist>syntax 1 1\nmap-clear 1 1\nmap-clone 1 1\nmap-delete 2 2\nmap-empty? 1 1\nmap-get 2 2\nmap-has? 2 1\nmap-keys 1 1\nmap-length 1 1\nmap-merge 2 1\nmap-new 0 1\nmap-set 3 1\nmap-values 1 1\nnil 0 1\nnil? 1 1\nrepr 1 1\nsource-cursor-eof? 1 1\nsource-cursor-new 2 1\nsource-cursor-peek 1 1\nsource-cursor-pos 1 1\nsource-cursor-read 1 2\nsource-cursor-set-pos 2 1\nsource-cursor-slice 3 1\nsource-cursor-span 3 1\nsource-origin-end 1 1\nsource-origin-end-column 1 1\nsource-origin-end-line 1 1\nsource-origin-path 1 1\nsource-origin-start 1 1\nsource-origin-start-column 1 1\nsource-origin-start-line 1 1\nstatic-assert 1 0\nstring-append 2 1\nstring-contains? 2 1\nstring-ends-with? 2 1\nstring-equal? 2 1\nstring-join 2 1\nstring-length 1 1\nstring-lower 1 1\nstring-replace 3 1\nstring-split 2 1\nstring-starts-with? 2 1\nstring-strip 1 1\nstring-upper 1 1\nstring-utf8-length 1 1\nsyntax-concat 2 1\nsyntax-get 2 1\nsyntax-length 1 1\nsyntax-slice 3 1\nsyntax>list 1 1\ntoken-column 1 1\ntoken-expansion-chain 1 1\ntoken-from-origin 2 1\ntoken-lexeme 1 1\ntoken-line 1 1\ntoken-origin 1 1\ntoken-slice 3 1\ntoken-with-lexeme 2 1\ntoken? 1 1\ntry-string>int 1 2\n"
end
# END GENERATED CT EFFECTS

# addr n -- in out flag: a compile-time built-in's effect (flag 0: none)
word ct-effect
    ct-effects
    with a n t tn in
        while tn @ 0 > do
            0
            with i in
                while i @ tn @ < if t @ i @ + c@ ' ' != else 0 end do i i @ 1 + ! end
                t @ i @ a @ n @ s=
                t t @ i @ + 1 + ! tn tn @ i @ - 1 - !
                t @ tn @ fx-num
                with v1 a1 n1 ok1 in
                    a1 @ 1 + n1 @ 1 - fx-num
                    with v2 a2 n2 ok2 in
                        t a2 @ 1 + ! tn n2 @ 1 - !
                        if v1 @ v2 @ 1 ret end
                    end
                end
            end
        end
        0 0 0
    end
end

# entry --: the lints on its ops (the seen definition of its name)
word lint-word
    dup lw-rec
    with e r in
        r @ 16 + @ r @ 24 + @ 0 0 0 0
        with p q da dn rep br in
            while p @ q @ < do
                p @ @ p @ p @ 48 + q @ < if p @ 48 + else 0 end
                with k o x in
                    k @ 6 == k @ 8 == or k @ 10 == or k @ 11 == or if
                        da 0 ! rep 0 !
                    else k @ 5 != if
                        da @ if rep @ not 2 lint? and else 0 end if
                            ct-tb-n @ lint-s swap !
                            "unreachable code after '" tb-append da @ dn @ tb-append "'" tb-append
                            "unreachable" o @ k @ 3 == if o @ 16 + @ else 1 end lint-at-op
                            rep 1 !
                        end
                    end end
                    k @ 4 == k @ 5 == or k @ 7 == or k @ 10 == or k @ 9 == or if br 1 ! end
                    k @ 3 == if
                        o @ 8 + @ o @ 16 + @ e @ @ e @ 8 + @ s= br @ not and 1 lint? and if
                            ct-tb-n @ lint-s swap !
                            "'" tb-append e @ @ e @ 8 + @ tb-append
                            "' calls itself before any branch or return: it never returns" tb-append
                            "self-recursion" o @ e @ 8 + @ lint-at-op
                        end
                    end
                    k @ 9 == if
                        "ret" dn swap ! da swap ! rep 0 !
                    else k @ 3 == if o @ 8 + @ o @ 16 + @ exit-word? else 0 end if
                        da o @ 8 + @ ! dn o @ 16 + @ ! rep 0 !
                    end end
                    4 lint? x @ 0 != and if
                        k @ 1 == x @ @ 4 == and if
                            ct-tb-n @ lint-s swap !
                            o @ 8 + @ 0 == if
                                "the condition is always false: what it guards never runs" tb-append
                            else
                                "the condition is always true (a loop that ends only by `break` is `begin ... again`)" tb-append
                            end
                            "idiom" o @ 1 lint-at-op
                        else k @ 3 == x @ @ 3 == and if
                            o @ 8 + @ o @ 16 + @ x @ 8 + @ x @ 16 + @
                            with a1 n1 a2 n2 in
                                a1 @ n1 @ "dup" s= a2 @ n2 @ "drop" s= and
                                a1 @ n1 @ "swap" s= a2 @ n2 @ "swap" s= and or if
                                    ct-tb-n @ lint-s swap !
                                    "`" tb-append a1 @ n1 @ tb-append " " tb-append a2 @ n2 @ tb-append
                                    "` does nothing" tb-append
                                    "idiom" o @ n1 @ lint-at-op
                                end
                            end
                        else k @ 7 == x @ @ 8 == and if
                            ct-tb-n @ lint-s swap !
                            "empty `for` body" tb-append
                            "idiom" o @ 3 lint-at-op
                        end end end
                    end
                    8 lint? x @ 0 != and if x @ @ 3 == else 0 end if
                        x @ 8 + @ x @ 16 + @ find-name in-tag
                        k @ 2 == if
                            "str" "a string literal"
                        else k @ 3 == if
                            o @ 8 + @ o @ 16 + @ find-name out-tag 0 0
                        else
                            0 0 0 0
                        end end
                        with wa wn ha hn ta tn in
                            wn @ 0 > hn @ 0 > and if wa @ wn @ ha @ hn @ s= not else 0 end if
                                ct-tb-n @ lint-s swap !
                                "'" tb-append x @ 8 + @ x @ 16 + @ tb-append "' takes " tb-append
                                wa @ wn @ tb-append " on top, but " tb-append
                                tn @ 0 > if
                                    ta @ tn @ tb-append
                                else
                                    "'" tb-append o @ 8 + @ o @ 16 + @ tb-append "'" tb-append
                                end
                                " leaves " tb-append ha @ hn @ tb-append
                                "typed-effects" x @ x @ 16 + @ lint-at-op
                            end
                        end
                    end
                    16 lint? k @ 1 == and if o @ 8 + @ dup 0 < swap 255 > or else 0 end if
                        x @ 0 == if e @ @ e @ 8 + @ "main" s= opt-lib @ not and
                        else x @ @ 3 == if x @ 8 + @ x @ 16 + @ "exit" s= else 0 end end
                        if
                            ct-tb-n @ lint-s swap !
                            "exit code " tb-append o @ 8 + @ tb-dec " is truncated to " tb-append
                            o @ 8 + @ 255 band tb-dec " by the kernel" tb-append
                            "exit-code" o @ o @ 8 + @ dec-len lint-at-op
                        end
                    end
                end
                p p @ 48 + !
            end
        end
        e @ @ e @ 8 + @ "main" s= opt-lib @ not and 32 lint? and if
            e @ fx-read
            fx-ok @ if fx-out @ 0 >= fx-out @ 1 != and else 0 end if
                ct-tb-n @ lint-s swap !
                "'main' is documented to leave " tb-append fx-out @ tb-dec
                " item(s): the exit code is its top cell, 0 when it leaves nothing" tb-append
                "main-effect" lint-s @ tb-take str-text r @ 8 + @ r @ 32 + @ r @ lw-col 4 lint-report
            end
        end
    end
end

# entry -- flag: its ops are logged, and it is of a file of the program's
# own, written there
word lint-own?
    lw-rec
    with r in
        r @ 40 + @ if r @ 8 + @ own-file? r @ 56 + @ 0 != and else 0 end
    end
end

# --: --check-references: the words named in the definitions (each, run or
# not) that are not defined are errors, as l2c reports them (the
# diagnostics before them dropped)
word check-references
    opt-chkref @ not if ret end
    dg-n 0 ! dg-warns 0 !
    0
    with i in
        while i @ nwords @ < do
            i @ 128 * dict +
            with e in
                e @ 96 + @ 0 == if
                    e @ @ e @ 8 + @ find-name
                    with s in
                        s @ if s @ lw-rec 40 + @ else 0 end if s @ refs-of end
                    end
                end
            end
            i i @ 1 + !
        end
    end
    dg-errs @ if dg-finish end
end

# entry --: the unknown words its ops name
word refs-of
    dup lw-rec
    with e r in
        r @ 16 + @
        with p in
            while p @ r @ 24 + @ < do
                p @ @ dup 3 == swap 12 == or if
                    p @ 8 + @ p @ 16 + @
                    with a n in
                        # (not l2s's names of a with's words, nor CT, the
                        # compile-time built-ins and quotations, words in l2c)
                        a @ n @ "exit" s= a @ n @ "get_addr" s= or a @ n @ "CT" s= or
                        n @ 4 >= if a @ 4 "__wl" s= else 0 end or
                        n @ 7 >= if a @ 7 "__with_" s= else 0 end or
                        a @ n @ ct-builtin-id 0 != or a @ c@ '`' == or
                        not if a @ n @ find-name 0 == else 0 end if
                            ct-tb-n @
                            with s in
                                "'" tb-append e @ @ e @ 8 + @ tb-append "' refers to unknown word '" tb-append
                                a @ n @ tb-append "'" tb-append
                                s @ tb-take str-text
                            end
                            "reported by --check-references; a word that is never emitted or run would otherwise compile"
                            note+
                            a @ n @ did-you-mean
                            p @ 40 + @ file-abs-path str-text
                            with ma mn pa pn in
                                "error" "reference-unknown" ma @ mn @ pa @ pn @ p @ 24 + @ p @ 32 + @ 1 dg-render
                            end
                            dg-errs dg-errs @ 1 + !
                        end
                    end
                end
                p p @ 48 + !
            end
        end
    end
end

inline word opt-chkref 0x20000b60 end   # --check-references

# file name-addr name-n -- count: the tokens of that text in the file
word count-lexeme
    lex-state
    with f na nn c e l d mf t n tl in
        cur f @ 40 + @ ! src-end f @ 32 + @ ! lineno 1 ! mfloor mdepth @ !
        0
        with k in
            begin
                token
                tok-len @ 0 == if break end
                tok @ tok-len @ na @ nn @ s= if k k @ 1 + ! end
            again
            c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
            k @
        end
    end
end

# entry -- flag: a word or its address named in another definition's ops
word lint-referenced?
    dup lw-rec
    with e r in
        lg-buf
        with p in
            while p @ lg-buf lg-n @ + < do
                p @ r @ 16 + @ >= p @ r @ 24 + @ < and r @ 40 + @ and not if
                    p @ @ dup 3 == swap 12 == or if
                        p @ 8 + @ p @ 16 + @ e @ @ e @ 8 + @ s= if 1 ret end
                    end
                end
                p p @ 48 + !
            end
        end
        0
    end
end

# --: the lints on the definitions of the program's files, in the order
# their names were first defined, then those of the unused words and imports
word run-lints
    lint-on @ 0 == if ret end
    0
    with i in
        while i @ nwords @ < do
            i @ 128 * dict +
            with e in
                e @ 96 + @ 0 == if
                    e @ @ e @ 8 + @ find-name
                    with s in
                        s @ if s @ lint-own? else 0 end if s @ lint-word end
                    end
                end
            end
            i i @ 1 + !
        end
    end
    64 lint? opt-lib @ not and if
        0
        with i in
            while i @ nwords @ < do
                i @ 128 * dict +
                with e in
                    e @ 96 + @ 0 == if
                        e @ @ e @ 8 + @ find-name
                        with s in
                            s @ if s @ lint-own? else 0 end if
                                s @ @ s @ 8 + @ "main" s= not if s @ lint-referenced? not else 0 end if
                                    0
                                    with k in
                                        nfiles @ for
                                            nfiles @ r@ - files entry
                                            dup own-file? if
                                                s @ @ s @ 8 + @ count-lexeme k k @ rot + !
                                            else
                                                drop
                                            end
                                        end
                                        k @ 1 <= if
                                            s @ lw-rec
                                            with r in
                                                ct-tb-n @ lint-s swap !
                                                "'" tb-append s @ @ s @ 8 + @ tb-append "' is never used" tb-append
                                                "unused" lint-s @ tb-take str-text
                                                r @ 8 + @ r @ 32 + @ r @ lw-col 4 lint-report
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                i i @ 1 + !
            end
        end
    end
    128 lint? if lint-imports end
end

inline word closure 0x5d370000 end      # lint-imports: the files an import reaches (a byte each)

# --: unused-import: an import of the program's whose files (it and those
# it imports) define nothing the importing file names
word lint-imports
    0
    with ei in
        while ei @ nedges @ < do
            ei @ 48 * edges +
            with g in
                g @ @ own-file? if
                    closure nfiles @ 0 fill-bytes
                    g @ 40 + @ files - 64 / closure + 1 c!
                    # (the files the files reached import, until none is new)
                    1
                    with more in
                        while more @ do
                            more 0 !
                            0
                            with j in
                                while j @ nedges @ < do
                                    j @ 48 * edges +
                                    with h in
                                        h @ @ files - 64 / closure + c@
                                        h @ 40 + @ files - 64 / closure + c@ 0 == and if
                                            h @ 40 + @ files - 64 / closure + 1 c! more 1 !
                                        end
                                    end
                                    j j @ 1 + !
                                end
                            end
                        end
                    end
                    0
                    with defines in
                        0
                        with i in
                            while i @ nwords @ < do
                                i @ 128 * dict +
                                with e in
                                    e @ 80 + @ if e @ lw-rec 8 + @ else 0 end
                                    dup if files - 64 / closure + c@ end if defines 1 ! end
                                end
                                i i @ 1 + !
                            end
                        end
                        defines @ if g @ @ g @ lint-uses? not else 0 end if
                            ct-tb-n @ lint-s swap !
                            "nothing that the import of '" tb-append g @ 24 + @ g @ 32 + @ tb-append
                            "' defines is used in this file" tb-append
                            "unused-import" lint-s @ tb-take str-text g @ @ g @ 8 + @ g @ 16 + @ 6 lint-report
                        end
                    end
                end
            end
            ei ei @ 1 + !
        end
    end
end

# file edge -- flag: a token of the file names a word defined in a file the
# import reaches (closure)
word lint-uses?
    drop
    lex-state
    with f c e l d mf t n tl in
        cur f @ 40 + @ ! src-end f @ 32 + @ ! lineno 1 ! mfloor mdepth @ !
        0
        with k in
            begin
                token
                tok-len @ 0 == if break end
                tok @ tok-len @ find-name
                dup if lw-rec 8 + @ end
                dup if files - 64 / closure + c@ end
                if k 1 ! break end
            again
            c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
            k @
        end
    end
end

# ---- --diagnostics-format json and sarif: each diagnostic a record

# addr n --: as a JSON string (UTF-8 kept), into the output
word json-str
    '"' emit
    with a n in
        n @ for
            a @ n @ + r@ - c@
            with c in
                c @ '"' == if "\\\"" type
                else c @ '\\' == if "\\\\" type
                else c @ '\n' == if "\\n" type
                else c @ '\r' == if "\\r" type
                else c @ '\t' == if "\\t" type
                else c @ 8 == if "\\b" type
                else c @ 12 == if "\\f" type
                else c @ 32 < if
                    "\\u00" type c @ 4 shr et-hex emit c @ 15 band et-hex emit
                else
                    c @ emit
                end end end end end end end end
            end
        end
    end
    '"' emit
end

# addr n --: lines (each ending with a newline) as a JSON array of strings
word json-lines
    '[' emit
    0
    with b n first in
        while n @ 0 > do
            0
            with k in
                while b @ k @ + c@ '\n' != do k k @ 1 + ! end
                first @ if ',' emit end first 1 !
                b @ k @ json-str
                b b @ k @ + 1 + ! n n @ k @ - 1 - !
            end
        end
    end
    ']' emit
end

# path-addr path-n line column --: the fixes of the helps a did-you-mean
# gives, as l2c's: the name suggested in place of the text at the place
# (up to white space); and of an idiom lint's `A B` that does nothing, the
# two words deleted (fx-buf: line, column, length, replacement)
word dg-fixes
    fx-n 0 !
    with pa pn line col in
        pa @ pn @ line @ source-line not if
            2drop ret
        end
        col @ 1 - 0
        with sa sn i k in
            i @ sn @ > if ret end
            fx-ca @ fx-cn @ "warning-idiom" s= if fx-ma @ c@ '`' == else 0 end if
                sa @ i @ + sn @ i @ - line @ col @ idiom-fix
            end
            while i @ k @ + sn @ < if sa @ i @ + k @ + c@ c-space? not else 0 end do k k @ 1 + ! end
            k @ 0 == if ret end
            hp-buf hp-n @
            with b n in
                while n @ 0 > do
                    0
                    with j in
                        while b @ j @ + c@ '\n' != do j j @ 1 + ! end
                        j @ 17 >= if
                            b @ 14 "did you mean '" s= b @ j @ + 2 - 2 "'?" s= and
                        else 0 end
                        if
                            fx-buf fx-n @ + line @ !
                            fx-buf fx-n @ + 8 + col @ !
                            fx-buf fx-n @ + 16 + k @ !
                            fx-buf fx-n @ + 24 + b @ 14 + !
                            fx-buf fx-n @ + 32 + j @ 16 - !
                            fx-n fx-n @ 40 + !
                        end
                        b b @ j @ + 1 + ! n n @ j @ - 1 - !
                    end
                end
            end
        end
    end
end

inline word fx-ca 0x20000af0 end        # the diagnostic dg-fixes gives the fixes
inline word fx-cn 0x20000af8 end        # of: its code and message
inline word fx-ma 0x20000b00 end
inline word fx-mn 0x20000b08 end

# rest-addr rest-n line column --: the fix of an idiom lint's "`A B` does
# nothing" when the line has A and B there (fx-ma, fx-mn the message)
word idiom-fix
    with ra rn line col in
        fx-ma @ 1 + fx-mn @ 1 -
        with ma mn in
            0
            with sp in
                while sp @ mn @ < if ma @ sp @ + c@ ' ' != else 0 end do sp sp @ 1 + ! end
                sp @ mn @ >= if ret end
                sp @ 1 +
                with t in
                    while t @ mn @ < if ma @ t @ + c@ '`' != else 0 end do t t @ 1 + ! end
                    t @ mn @ >= if ret end
                    ma @ t @ + mn @ t @ - "` does nothing" s= not if ret end
                    sp @ t @ sp @ - 1 -
                    with la lb in
                        rn @ la @ < if ret end
                        ra @ la @ ma @ la @ s= not if ret end
                        la @
                        with gap in
                            while gap @ rn @ < if ra @ gap @ + c@ dup ' ' == swap '\t' == or else 0 end do
                                gap gap @ 1 + !
                            end
                            gap @ la @ > rn @ gap @ - lb @ >= and if
                                ra @ gap @ + lb @ ma @ sp @ + 1 + lb @ s= if
                                    fx-buf fx-n @ + line @ !
                                    fx-buf fx-n @ + 8 + col @ !
                                    fx-buf fx-n @ + 16 + gap @ lb @ + !
                                    fx-buf fx-n @ + 24 + 0 !
                                    fx-buf fx-n @ + 32 + 0 !
                                    fx-n fx-n @ 40 + !
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

inline word fx-n 0x20000a58 end         # the fixes (40 bytes each: line, column,
inline word fx-buf 0x5d500000 end       # length, replacement, its length)

# label code message path line column length --: dg-render's diagnostic
# as a record: a JSON line in dg-buf (json), or a SARIF result kept for the
# log (sarif)
word dg-record
    obuf @ on @
    with la ln ca cn ma mn pa pn line col len sb so in
        pn @ 0 > line @ 0 > and
        with located in
            located @ not if line 0 ! col 0 ! len 0 ! else
                col @ 0 > if len len @ 1 max ! else len 0 ! end
            end
            fx-n 0 !
            fx-ca ca @ ! fx-cn cn @ ! fx-ma ma @ ! fx-mn mn @ !
            located @ if pa @ pn @ line @ col @ dg-fixes end
            opt-dfmt @ 1 == if
                obuf dg-buf ! on dg-n @ !
                "{\"severity\":" type la @ ln @ json-str
                ",\"code\":" type ca @ cn @ json-str
                ",\"message\":" type ma @ mn @ json-str
                ",\"path\":" type located @ if pa @ pn @ json-str else "null" type end
                ",\"line\":" type line @ put-dec ",\"column\":" type col @ put-dec
                ",\"length\":" type len @ put-dec
                ",\"notes\":" type nt-buf nt-n @ json-lines
                ",\"helps\":" type hp-buf hp-n @ json-lines
                ",\"fixes\":[" type
                0
                with i in
                    while i @ fx-n @ < do
                        fx-buf i @ +
                        with f in
                            i @ if ',' emit end
                            "{\"line\":" type f @ @ put-dec ",\"column\":" type f @ 8 + @ put-dec
                            ",\"length\":" type f @ 16 + @ put-dec ",\"replacement\":" type
                            f @ 24 + @ f @ 32 + @ json-str '}' emit
                        end
                        i i @ 40 + !
                    end
                end
                "]}" say
                dg-n on @ !
            else
                # (a line of dg-buf, as json's: sarif-log joins them)
                obuf dg-buf ! on dg-n @ !
                "{\"ruleId\":" type cn @ if ca @ cn @ else "l2" end json-str
                ",\"level\":" type
                la @ ln @ "error" s= if "error" else la @ ln @ "warning" s= if "warning" else "note" end end json-str
                ",\"message\":{\"text\":" type ma @ mn @ json-str '}' emit
                located @ if
                    ",\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":" type pa @ pn @ json-str
                    "},\"region\":{\"startLine\":" type line @ put-dec
                    col @ if
                        ",\"startColumn\":" type col @ put-dec ",\"endColumn\":" type col @ len @ + put-dec
                    end
                    "}}}]" type
                end
                fx-n @ if
                    ",\"fixes\":[" type
                    0
                    with i in
                        while i @ fx-n @ < do
                            fx-buf i @ +
                            with f in
                                i @ if ',' emit end
                                "{\"description\":{\"text\":" type
                                ct-tb-n @
                                with s in
                                    f @ 32 + @ if
                                        "replace with '" tb-append f @ 24 + @ f @ 32 + @ tb-append "'" tb-append
                                    else
                                        "delete" tb-append
                                    end
                                    ct-tb s @ + ct-tb-n @ s @ - json-str
                                    ct-tb-n s @ !
                                end
                                "},\"artifactChanges\":[{\"artifactLocation\":{\"uri\":" type pa @ pn @ json-str
                                "},\"replacements\":[{\"deletedRegion\":{\"startLine\":" type f @ @ put-dec
                                ",\"startColumn\":" type f @ 8 + @ put-dec
                                ",\"endColumn\":" type f @ 8 + @ f @ 16 + @ + put-dec
                                "},\"insertedContent\":{\"text\":" type f @ 24 + @ f @ 32 + @ json-str
                                "}}]}]}" type
                            end
                            i i @ 40 + !
                        end
                    end
                    ']' emit
                end
                nt-n @ hp-n @ or if
                    ",\"properties\":{\"notes\":" type nt-buf nt-n @ json-lines
                    ",\"helps\":" type hp-buf hp-n @ json-lines '}' emit
                end
                '}' emit nl
                dg-n on @ !
            end
        end
        obuf sb @ ! on so @ !
    end
    nt-n 0 ! hp-n 0 !
end

# --: sarif's log, of the results kept, on stderr
word sarif-log
    opt-dfmt @ 2 != if ret end
    obuf errbuf ! on 0 !
    "{\"$schema\":\"https://json.schemastore.org/sarif-2.1.0.json\",\"version\":\"2.1.0\"," type
    "\"runs\":[{\"tool\":{\"driver\":{\"name\":\"l2\"}},\"results\":[" type
    2 errbuf on @ write-all
    # (the records, one a line in dg-buf, joined by commas)
    obuf errbuf ! on 0 !
    dg-buf dg-n @
    with b n in
        while n @ 0 > do
            0
            with k in
                while b @ k @ + c@ '\n' != do k k @ 1 + ! end
                b @ dg-buf > if ',' emit end
                b @ k @ type
                b b @ k @ + 1 + ! n n @ k @ - 1 - !
            end
        end
    end
    dg-n 0 !
    "]}]}" say
    2 errbuf on @ write-all
    opt-dfmt 0 !
end

# severity-addr severity-n message-addr message-n --: a notice (of a
# definition made again, a control word overridden) as a record
word notice-record
    with sa sn ma mn in
        0 0 dg-n @ 0 0 0
        with z1 z2 d0 l c n in
            nt-n @ hp-n @
            with nn hn in
                nt-n 0 ! hp-n 0 !
                sa @ sn @ 0 0 ma @ mn @ 0 0 0 0 0 dg-record
                nt-n nn @ ! hp-n hn @ !
            end
            # (json: written now, as l2c writes it)
            opt-dfmt @ 1 == if
                2 dg-buf d0 @ + dg-n @ d0 @ - write-all
                dg-n d0 @ !
            end
        end
    end
end

# n -- digits
word dec-width
    1 swap
    while dup 9 > do
        10 / swap 1 + swap
    end
    drop
end

# path-a path-n line -- addr n flag: the line of the file (read again,
# as l2c reads it)
word source-line
    with pa pn ln in
        src-scr 0x800000 + pa @ pn @ cmd-str drop
        src-scr 0x800000 + 0 0 sys-open
        dup 0 < if
            drop 0 0 0 ret
        end
        with fd in
            src-scr 0
            with p total in
                begin
                    fd @ p @ total @ + 1048576 sys-read
                    dup 0 > if
                        total swap total @ + !
                    else
                        drop break
                    end
                again
                fd @ sys-close drop
                p @ total @ + 0 c!
                ln @ 1 - for
                    while p @ c@ 0 != if p @ c@ '\n' != else 0 end do
                        p p @ 1 + !
                    end
                    p @ c@ 0 == if
                        0 0 0 ret
                    end
                    p p @ 1 + !
                end
                p @ c@ 0 == ln @ 1 > and if
                    0 0 0 ret
                end
                0
                with k in
                    while p @ k @ + c@ dup 0 != swap '\n' != and do
                        k k @ 1 + !
                    end
                    k @ 0 > if p @ k @ + 1 - c@ '\r' == else 0 end if
                        k k @ 1 - !
                    end
                    p @ k @ 1
                end
            end
        end
    end
end

# level-a level-n code-a code-n msg-a msg-n path-a path-n line col len --:
# the diagnostic, with the notes and helps made, into dg-buf
word dg-render
    opt-dfmt @ if
        dg-record ret
    end
    obuf @ on @
    with la ln ca cn ma mn pa pn line col len sb so in
        obuf dg-buf ! on dg-n @ !
        la @ ln @ type
        cn @ 0 > if
            "[" type ca @ cn @ type "]" type
        end
        ": " type ma @ mn @ type nl
        pn @ 0 > if pa @ c@ '<' == else 0 end if
            # (a place in a text of compile-time code's: alone, as l2c's)
            "  --> " type pa @ pn @ type ":" type line @ put-dec
            col @ 0 > if ":" type col @ put-dec end
            nl
        else pn @ 0 > line @ 0 > and if
            "  --> " type pa @ pn @ type ":" type line @ put-dec
            col @ 0 > if
                ":" type col @ put-dec
            end
            nl
            pa @ pn @ line @ source-line not if
                2drop
                nt-buf nt-n @ "= note: " 0 dg-lines
                hp-buf hp-n @ "help: " 0 dg-lines
            else
                line @ dec-width
                with sa sn pad in
                    "  " type pad @ for ' ' emit end " |" say
                    "  " type line @ put-dec " | " type sa @ sn @ type nl
                    col @ 0 > if
                        "  " type pad @ for ' ' emit end " | " type
                        col @ 1 - for ' ' emit end
                        len @ 1 max for '^' emit end
                        nl
                    end
                    nt-buf nt-n @ " | = note: " pad @ dg-lines
                    hp-n @ 0 > if
                        "  " type pad @ for ' ' emit end " |" say
                        hp-buf hp-n @ " = help: " pad @ dg-lines
                    end
                end
            end
        else
            nt-buf nt-n @ "= note: " 0 dg-lines
            hp-buf hp-n @ "help: " 0 dg-lines
        end end
        dg-n on @ !
        obuf sb @ ! on so @ !
    end
    nt-n 0 ! hp-n 0 !
end

# --: the diagnostics reported, their count, and exit 1
word dg-finish
    opt-dfmt @ 2 == if
        sarif-log
        dg-errs @ 0 > if 1 exit end
        dg-warns 0 ! ret
    end
    2 dg-buf dg-n @ write-all
    obuf errbuf ! on 0 !
    # (records carry no count line; sarif's log is written at the end)
    opt-dfmt @ if
        dg-n 0 !
        dg-errs @ 0 > if
            sarif-log 1 exit
        end
        dg-warns 0 ! ret
    end
    dg-errs @ 0 > if
        nl dg-errs @ put-dec
        dg-warns @ 0 > if
            " error(s) and " type dg-warns @ put-dec " warning(s) emitted" say
        else
            " error(s) emitted" say
        end
    else
        dg-warns @ 0 > if
            nl dg-warns @ put-dec " warning(s) emitted" say
        end
    end
    2 errbuf on @ write-all
    dg-n 0 !
    dg-errs @ 0 > if
        1 exit
    end
    dg-warns 0 !
end

# The control frame open innermost (a with block's is not one of l2c's):
# "inside 'NAME' block opened at LINE:COLUMN"
word frame-note
    dg-fn @ if
        dg-fa @ dg-fn @ note+ ret
    end
    # (a list literal opened in the innermost block: l2c's innermost)
    lst-n @ if
        lst-n @ 1 - 8 * lsts + @ ctl-n @ == if
            lst-n @ 1 - 16 * lstp +
            ct-tb-n @
            with p s in
                "inside 'list' block opened at " tb-append p @ @ tb-dec ":" tb-append p @ 8 + @ tb-dec
                s @ tb-take str-text note+
            end
            ret
        end
    end
    ctl-n @
    with i in
        begin
            i @ 0 <= if
                ret
            end
            i @ 1 - 48 * ctl-fr + 8 + @ 4 == i @ 1 - 16 * ctl + @ 0 == or not if
                break
            end
            i i @ 1 - !
        again
        i @ 1 - 48 * ctl-fr +
        ct-tb-n @
        with f s in
            "inside '" tb-append
            f @ 8 + @ dup 0 == if
                drop f @ 16 + @ -1 == if "if" else "else" end
            else
                frame-name
            end
            tb-append
            "' block opened at " tb-append f @ 24 + @ tb-dec ":" tb-append f @ 40 + @ tb-dec
            s @ tb-take str-text note+
        end
    end
end

# block-type -- addr n
word frame-name
    match
        [1] => "while" [2] => "for" [3] => "begin" [6] => "while_open" [5] => "match"
        [_] => "if"
    end
end

# --: "compile-time stack: A -> B", the compile-time words running
word stack-note
    dg-nostack @ if
        ret
    end
    cs-n @ ct-cfloor @ > if
        ct-tb-n @
        with s in
            "compile-time stack: " tb-append
            ct-cfloor @ 0
            with i shown in
                while i @ cs-n @ < do
                    i @ 8 * ct-cstack + @
                    with fr in
                        fr @ 0x4000000000000000 band if
                            fr @ 0x3fffffffffffffff band
                            dup if
                                shown @ if " -> " tb-append end
                                40 * ct-locs + dup 24 + @ swap 32 + @ tb-append
                                shown 1 !
                            else
                                drop
                            end
                        else
                            shown @ if " -> " tb-append end
                            fr @ @ fr @ 8 + @ tb-append
                            shown 1 !
                        end
                    end
                    i i @ 1 + !
                end
            end
            s @ tb-take str-text note+
        end
    end
end

# code-addr code-n -- flag: an error at the built-in compile-time code
# called (one of compile-time code, not one of ct-parser-*)
word op-loc?
    with ca cn in
        ct-op-loc @ 0 == if
            0 ret
        end
        ca @ cn @ ct-code? cs-n @ ct-cfloor @ > or not if
            0 ret
        end
        cn @ 10 >= if ca @ 10 "ct-parser-" s= not else 1 end
    end
end

# code-addr code-n -- flag: an error of compile-time code (its category
# ct_execution_error or ct_diagnostic)
word ct-code?
    with ca cn in
        cn @ 0 == if
            ct-calls @ 0 > ret
        end
        dg-cats ca @ cn @ tab-find not if
            2drop 0 ret
        end
        1 tab-field
        with a n in
            a @ n @ "ct_execution_error" s= a @ n @ "ct_diagnostic" s= or
        end
    end
end

# The parser's notes: the definition and the macro being read, the block
# open
word context-notes
    ct-tb-n @
    with s in
        cur-def @ 0 != if
            "while parsing definition '" tb-append cur-def @ @ cur-def @ 8 + @ tb-append "'" tb-append
            s @ tb-take str-text note+
        end
        cur-mac-n @ 0 > if
            "while parsing macro '" tb-append cur-mac @ cur-mac-n @ tb-append "'" tb-append
            s @ tb-take str-text note+
        end
        dg-emit @ 0 != if
            "while emitting '" tb-append dg-emit @ @ dg-emit @ 8 + @ tb-append "'" tb-append
            s @ tb-take str-text note+
        else
            frame-note
        end
    end
end

# msg-addr msg-len extra-addr extra-len file line --: an error at the
# file's line (with the token's column when it is on it), MSG or "MSG:
# EXTRA"; the compile goes on after it when it may
word fail-at
    rec-f file @ ! rec-ln tok-line @ !
    with ma mn xa xn f ln in
        ma @ mn @ xa @ xn @ dg-split
        with a n ca cn in
            pend-n @ if
                # (a handler failed: its error and the one dispatched, that
                # first when the dispatch was terminal, as l2c reports them)
                rec-term 0 !
                dg-n @
                with sn in
                    a @ n @ ca @ cn @ f @ ln @ dg-coded 2drop
                    pend-term @ if
                        dg-buf sn @ + dg-buf 0x800000 + dg-n @ sn @ - copy-bytes
                        pend-buf dg-buf sn @ + pend-n @ copy-bytes
                        dg-buf 0x800000 + dg-buf sn @ + pend-n @ + dg-n @ sn @ - copy-bytes
                        dg-n dg-n @ pend-n @ + !
                    else
                        pend-buf dg-buf dg-n @ + pend-n @ copy-bytes
                        dg-n dg-n @ pend-n @ + !
                    end
                    dg-errs dg-errs @ 1 + !
                    pend-n 0 !
                    dg-finish
                end
            end
            # (dispatched to compiler.error's handlers, as l2c dispatches the
            # errors it catches: a handler resuming retries, as nothing
            # changes the same error, up to the retry limit)
            rec-done @ not cn @ 0 > and if
                rec-f f @ ! rec-ln ln @ !
                dg-col @ dg-len @ dg-line @ dg-emit @ dg-xa @ dg-xn @ dg-fa @ dg-fn @ dg-nostack @ dg-noctx @
                dg-pa @ dg-pn @
                with c1 c2 c3 em xa1 xn1 fa1 fn1 ns1 nc1 pa1 pn1 in
                    a @ n @ ct-str
                    dg-cats ca @ cn @ tab-find if 1 tab-field else 2drop "unclassified_error" end
                    with m ka kn in
                        ka @ kn @ "emission_error" s= if 2 else 1 end
                        with st in
                            begin
                                dg-col c1 @ ! dg-len c2 @ ! dg-line c3 @ ! dg-emit em @ !
                                dg-xa xa1 @ ! dg-xn xn1 @ ! dg-fa fa1 @ ! dg-fn fn1 @ !
                                dg-nostack ns1 @ ! dg-noctx nc1 @ ! dg-pa pa1 @ ! dg-pn pn1 @ !
                                m @ st @ ca @ cn @ ka @ kn @ recover not if
                                    break
                                end
                            again
                        end
                    end
                    dg-col c1 @ ! dg-len c2 @ ! dg-line c3 @ ! dg-emit em @ !
                    dg-xa xa1 @ ! dg-xn xn1 @ ! dg-fa fa1 @ ! dg-fn fn1 @ !
                    dg-nostack ns1 @ ! dg-noctx nc1 @ ! dg-pa pa1 @ ! dg-pn pn1 @ !
                end
            end
            rec-done 0 ! rec-f 0 !
            a @ n @ ca @ cn @ f @ ln @ dg-coded
            with ca2 cn2 in
                jb-on @ if ca2 @ cn2 @ dg-recoverable? ct-calls @ 0 == and else 0 end
                dg-errs @ dg-max @ dup 0 == if drop 20 end < and if
                    skip-to-recovery
                    jb-throw
                end
                dg-finish
            end
        end
    end
end

# msg-addr msg-len extra-addr extra-len file line -- code-addr code-n: the
# error reported (the compile goes on)
word dg-error
    with f ln in
        dg-split f @ ln @ dg-coded
    end
end

# msg-addr msg-len extra-addr extra-len -- msg-addr msg-len code-addr
# code-n: the message ("MSG: EXTRA"), and its code: the one it names
# ("[CODE] MSG"), or the code of l2c's table for its text (none: 0 0)
word dg-split
    ct-tb-n @
    with ma mn xa xn s in
        xn @ 0 > if
            ma @ mn @ tb-append ": " tb-append xa @ xn @ tb-append
            s @ tb-take str-text
            with ta tn in
                ma ta @ ! mn tn @ !
            end
        end
        0 0
        with ca cn in
            mn @ 3 > if ma @ c@ '[' == else 0 end if
                1
                with k in
                    while k @ mn @ < if ma @ k @ + c@ dup ']' != swap ' ' != and else 0 end do
                        k k @ 1 + !
                    end
                    k @ 1 + mn @ < if ma @ k @ + c@ ']' == ma @ k @ + 1 + c@ ' ' == and else 0 end if
                        ca ma @ 1 + ! cn k @ 1 - !
                        ma ma @ k @ + 2 + ! mn mn @ k @ - 2 - !
                    end
                end
            end
            cn @ 0 == if
                ma @ mn @ dg-code-of
                with ta tn in
                    ca ta @ ! cn tn @ !
                end
            end
            # (l2c names no code for an error no table lists)
            ca @ cn @ "compile-error" s= if
                cn 0 !
            end
            ma @ mn @ ca @ cn @
        end
    end
end

# msg-addr msg-len code-addr code-n file line -- code-addr code-n: the
# error reported, its code known
word dg-coded
    with ma mn ca cn f ln in
        cn @ 0 == if
                nt-buf nt-buf 0x80000 + nt-n @ copy-bytes
                nt-n @ nt-n 0 !
                stack-note
                with k in
                    nt-buf 0x80000 + nt-buf nt-n @ + k @ copy-bytes
                    nt-n nt-n @ k @ + !
                end
            end
            cn @ 0 > if
                dg-helps ca @ cn @ tab-find if
                    with ha hn in
                        # (the code's note first, then those given)
                        nt-buf nt-buf 0x80000 + nt-n @ copy-bytes
                        nt-n @ nt-n 0 !
                        ha @ hn @ 1 tab-field note+
                        stack-note
                        with k in
                            nt-buf 0x80000 + nt-buf nt-n @ + k @ copy-bytes
                            nt-n nt-n @ k @ + !
                        end
                        ha @ hn @ 2 tab-field dup if help+ else 2drop end
                        ha @ hn @ 3 tab-field dup if help+ else 2drop end
                    end
                else
                    2drop
                    nt-buf nt-buf 0x80000 + nt-n @ copy-bytes
                    nt-n @ nt-n 0 !
                    stack-note
                    with k in
                        nt-buf 0x80000 + nt-buf nt-n @ + k @ copy-bytes
                        nt-n nt-n @ k @ + !
                    end
                end
            end
            dg-noctx @ not if
                context-notes
            end
            rec-term @ if
                ct-tb-n @
                with s in
                    "error recovery retry limit (" tb-append rec-term @ tb-dec ") reached" tb-append
                    s @ tb-take str-text note+
                end
                rec-term 0 !
            end
            dg-xn @ if
                dg-xa @ dg-xn @ note+
            end
            0 0 0
            with col len line in
                dg-col @ 0 > if
                    col dg-col @ ! len dg-len @ ! line dg-line @ !
                else
                    ca @ cn @ op-loc? if
                        # (an error of a built-in compile-time code called: at
                        # the call)
                        ct-op-loc @ 40 * ct-locs +
                        with l in
                            col l @ 16 + @ ! len 1 ! line l @ 8 + @ ! f l @ @ !
                        end
                    else
                    line ln @ !
                    tok @ tok-len @ tok-line @
                    # (at the token dispatched, as l2c's, when the error is at
                    # the token's place; an error of compile-time code at the
                    # last token read)
                    ln @ tok-line @ == f @ file @ == and dsp-file @ file @ == and dsp-len @ 0 > and
                    ca @ cn @ ct-code? not and if
                        drop drop drop dsp @ dsp-len @ dsp-line @ line dsp-line @ !
                    end
                    with ta tn tl in
                        tl @ line @ == f @ file @ == and tn @ 0 > and if
                            f @ 0 != if ta @ f @ 40 + @ >= ta @ f @ 32 + @ < and else 0 end if
                                col ta @ col-of ! len tn @ !
                                ta @ tn @ "\n" has-text? if
                                    len 1 !
                                end
                            end
                        end
                    end
                    end
                end
                "error" ca @ cn @ ma @ mn @
                dg-pn @ if
                    dg-pa @ dg-pn @
                else
                    f @ 0 != if f @ file-abs-path str-text else 0 0 end
                end
                line @ col @ len @ dg-render
            end
            dg-errs dg-errs @ 1 + !
            # (what was set for this error, used by each report of it)
            dg-col 0 ! dg-noctx 0 ! dg-xn 0 ! dg-fn 0 ! dg-nostack 0 ! dg-pn 0 !
            ca @ cn @
    end
end

# msg-addr msg-len --: at the token's line
word fail 0 0 file @ tok-line @ fail-at end

# msg-addr msg-len --: at the token itself
word fail-here
    dg-col tok-column ! dg-len tok-len @ ! dg-line tok-line @ !
    tok @ tok-len @ "\n" has-text? if
        dg-len 1 !
    end
    fail
end

# msg-addr msg-len --: at the token dispatched last, without the parser's
# notes (as l2c's checks at the end of the input)
word fail-dsp
    dg-col dsp @ col-of ! dg-len dsp-len @ ! dg-line dsp-line @ ! dg-noctx 1 !
    0 0 dsp-file @ dsp-line @ fail-at
end

# msg-addr msg-len --: an error at the token dispatched, in its context
word fail-at-dsp
    dg-col dsp @ col-of ! dg-len dsp-len @ ! dg-line dsp-line @ !
    0 0 dsp-file @ dsp-line @ fail-at
end

# --: the token is the one dispatched
word disp-set
    dsp tok @ ! dsp-len tok-len @ ! dsp-line tok-line @ ! dsp-file file @ !
end

# msg-addr msg-len --: and the token (": TOKEN" after the message, unless
# it names its code)
word fail-tok
    over c@ '[' == ct-calls @ 0 > or if
        fail ret
    end
    tok @ tok-len @ file @ tok-line @ fail-at
end

# msg-addr msg-len --: without a place
word die
    obuf errbuf ! on 0 !
    "l2s: " type say
    2 errbuf on @ write-all
    1 exit
end

# After an error parsing may go on from: the input up to the next form
# (as l2c's), the definitions open dropped
word skip-to-recovery
    cur-def @ 0 != cur-mac-n @ 0 == and cur-mac-n @ 0 >
    with iw im in
        begin
            cur @ lineno @ mdepth @
            token
            tok-len @ 0 == if
                drop drop drop break
            end
            with oc ol od in
                "word" tok= ":asm" tok= or ":py" tok= or "extern" tok= or "macro" tok= or
                "const" tok= or "import" tok= or "inline" tok= or "preserve" tok= or "priority" tok= or if
                    mdepth @ od @ == if
                        cur oc @ ! lineno ol @ !
                    else
                        tok @ tok @ tok-len @ + push-input
                        cur tok @ !
                    end
                    break
                end
                iw @ if
                    "end" tok= tok-column 1 == and if
                        break
                    end
                else
                    ";" tok= "end" tok= im @ not and or if
                        break
                    end
                end
            end
        again
    end
    ctl-n 0 ! wdepth 0 ! cur-def 0 ! cur-mac-n 0 ! lst-n 0 ! in-rword 0 ! defining 0 !
    chain-line -1 ! blk-type 0 ! prio-set 0 !
end

# ---- Tokens ----------------------------------------------------------------

inline word more cur @ src-end @ < end

inline word peek cur @ c@ end

word adv
    peek '\n' == if
        lineno lineno @ 1 + !
    end
    cur cur @ 1 + !
end

# c -- flag: a token of its own
# c -- flag: white space (as C's isspace)
word space?
    with c in
        c @ 32 == c @ 9 >= c @ 13 <= and or
    end
end

word single?
    with c in
        c @ '(' == c @ ')' == or c @ '[' == or c @ ']' == or
        c @ '{' == or c @ '}' == or c @ ';' == or c @ ',' == or
    end
end

# White space and comments.
word skip
    begin
        more not if
            break
        end
        peek '#' == if
            while more if peek '\n' != else 0 end do
                adv
            end
        else
            peek space? not if
                break
            end
            adv
        end
    again
end

# -- flag: the next character goes on with a word (as in l2c, one ends at
# white space, a comment, a quote, a backtick, \` and the one-character
# tokens)
word word-char?
    peek space? if
        0 ret
    end
    peek '#' == peek '"' == or peek '\'' == or peek '`' == or if
        0 ret
    end
    sep-len if
        0 ret
    end
    peek '\\' == cur @ 1 + src-end @ < and if
        cur @ 1 + c@ '`' != ret
    end
    1
end

# up to the closing quote q, past escapes
word scan-quoted
    with q in
        adv
        while more if peek q @ != else 0 end do
            peek '\\' == if
                adv
            end
            more if
                adv
            end
        end
        more not if
            q @ '"' == if
                # (at its quote, as l2c's reader reports it, the source being
                # read whole first)
                dg-col tok @ col-of ! dg-len 1 ! dg-line tok-line @ ! dg-noctx 1 !
                "unterminated string literal" fail
            end
            lexscan @ if
                ret
            end
            "unterminated literal" fail
        end
        adv
    end
end

# --: the file read whole once, as l2c's reader reads it first: an
# unterminated string is reported before the errors of the code before it
# py? --: past an :asm (or :py) body's text, up to its `}` (`;` comments,
# or `#` ones, run to the line's end)
word raw-skip
    if '#' else ';' end
    with c in
        while more if peek '}' != else 0 end do
            peek c @ == if
                while more if peek 10 != else 0 end do
                    adv
                end
            else
                adv
            end
        end
    end
end

word lex-prescan
    cur @ lineno @ tok @ tok-len @ tok-line @ tok-count @ ltok @ ltok-len @ ltok-line @ ltok-file @
    with a b c d e f g h i j in
        lexscan 1 !
        0 0
        with st py in
        begin
            token
            tok-len @ 0 == if
                break
            end
            # (an :asm or :py body is text, not tokens: skipped)
            st @ 0 == if
                ":asm" tok= ":py" tok= or if
                    st 1 ! py ":py" tok= !
                    continue
                end
            end
            st @ 1 == if
                st 2 !
                continue
            end
            st @ 2 == if
                "(" tok= py @ not and if
                    st 3 !
                    continue
                end
                st 0 !
                "{" tok= if
                    py @ raw-skip
                    continue
                end
            end
            st @ 3 == if
                ")" tok= if
                    st 2 !
                end
                continue
            end
            tok @ c@ '\'' == tok-len @ 2 >= and if
                tok @ tok-len @ + 1 - c@ '\'' == if
                    char-literal-ok? not if
                        lexscan 0 ! char-error
                    end
                end
            end
        again
        end
        lexscan 0 !
        cur a @ ! lineno b @ ! tok c @ ! tok-len d @ ! tok-line e @ ! tok-count f @ !
        ltok g @ ! ltok-len h @ ! ltok-line i @ ! ltok-file j @ !
    end
end

# A quotation, up to its closing backtick: one inside its $( ) (with its
# strings and quotations) does not close it
word scan-quotation
    adv
    0 0
    with depth inner in
        begin
            more not if
                lexscan @ if
                    ret
                end
                "unterminated literal" fail
            end
            peek '\\' == if
                adv
                more if
                    adv
                end
                continue
            end
            peek '`' == if
                adv
                depth @ 0 == if
                    ret
                end
                inner inner @ not !
                continue
            end
            inner @ not depth @ 0 > and if
                peek '"' == if
                    adv
                    while more if peek '"' != else 0 end do
                        peek '\\' == if
                            adv
                        end
                        more if
                            adv
                        end
                    end
                end
                peek '(' == if
                    depth depth @ 1 + !
                end
                peek ')' == if
                    depth depth @ 1 - !
                end
            end
            inner @ not peek '$' == and if
                cur @ 1 + src-end @ < if
                    cur @ 1 + c@ '(' == if
                        depth depth @ 1 + !
                        adv
                    end
                end
            end
            more if
                adv
            end
        again
    end
end

# The next token: tok and tok-len (0 at the file's end).  A string or a
# character literal is one token, its quotes included.
# start end --: text read next, the input after it read when it ends
word push-input
    mdepth @ 1000 >= if
        "macro expansion too deep" fail
    end
    mdepth @ mstack entry
    with start e m in
        m @ cur @ !
        m @ 8 + src-end @ !
        m @ 16 + lineno @ !
        cur start @ !
        src-end e @ !
    end
    mdepth mdepth @ 1 + !
end

word pop-input
    mdepth mdepth @ 1 - !
    mdepth @ mstack entry
    with m in
        cur m @ @ !
        src-end m @ 8 + @ !
        lineno m @ 16 + @ !
    end
end

word token
    tok-len @ 0 > if
        ltok tok @ ! ltok-len tok-len @ ! ltok-line tok-line @ ! ltok-file file @ !
    end
    begin
        skip
        more if
            break
        end
        mdepth @ mfloor @ <= if
            break
        end
        pop-input
    again
    tok cur @ !
    tok-line lineno @ !
    more if
        peek '`' == if
            scan-quotation
        else peek '"' == peek '\'' == or if
            peek scan-quoted
        else
            sep-len dup if
                for
                    adv
                end
            else
                drop
                while more if word-char? else 0 end do
                    adv
                end
            end
        end
    end
    tok-len cur @ tok @ - !
    tok-len @ if
        tok-count tok-count @ 1 + !
    end
end

# a1 n1 a2 n2 -- flag
word s=
    rot over == if
        mem=
    else
        drop drop drop 0
    end
end

word tok= tok @ tok-len @ s= end

# -- addr n: the token after this one (read again by the next token)
word peek-token
    cur @ src-end @ lineno @ mdepth @ tok @ tok-len @ tok-line @
    with c e l d t n tl in
        token
        tok @ tok-len @
        cur c @ ! src-end e @ ! lineno l @ ! mdepth d @ !
        tok t @ ! tok-len n @ ! tok-line tl @ !
    end
end

# ---- Literals --------------------------------------------------------------

# c -- its value as a digit (36 when it is not one)
word digit-value
    with c in
        c @ '0' >= c @ '9' <= and if
            c @ '0' - ret
        end
        c @ 'a' >= c @ 'z' <= and if
            c @ 'a' - 10 + ret
        end
        c @ 'A' >= c @ 'Z' <= and if
            c @ 'A' - 10 + ret
        end
        36
    end
end

# d v radix -- flag: v * radix + d fits in 64 bits (v unsigned)
word fits?
    with d v radix in
        radix @ 10 == if
            v @ 0 < if 0 ret end
            v @ 1844674407370955161 < if 1 ret end
            v @ 1844674407370955161 == d @ 5 <= and ret
        end
        v @ 64 radix @ 2 == if 1 else radix @ 8 == if 3 else 4 end end - shr 0 ==
    end
end

# -- value 1, or 0 0 when the token is not an integer (as l2c reads one: a
# '_' only between digits, or once after the base's prefix; a decimal with
# a leading zero is not one, "000" is)
word parse-number
    tok @ tok-len @ 0 10 0 0 0 1 1 0
    with p n neg radix v digits big prev zero d0 in
        n @ 1 > if
            p @ c@ '-' == if
                neg 1 !
            end
            p @ c@ '-' == p @ c@ '+' == or if
                p p @ 1 + ! n n @ 1 - !
            end
        end
        n @ 2 > p @ c@ '0' == and if
            p @ 1 + c@ 32 bor
            with c in
                c @ 'x' == if
                    radix 16 !
                end
                c @ 'b' == if
                    radix 2 !
                end
                c @ 'o' == if
                    radix 8 !
                end
            end
            radix @ 10 != if
                p p @ 2 + ! n n @ 2 - !
                n @ 0 > if
                    p @ c@ '_' == if
                        p p @ 1 + ! n n @ 1 - !
                    end
                end
            end
        end
        d0 p @ !
        n @ for
            p @ c@
            dup '_' == if
                drop
                prev @ if
                    0 0 ret
                end
                prev 1 !
            else
                digit-value dup radix @ < if
                    dup 0 != if
                        zero 0 !
                    end
                    dup v @ radix @ fits? not if
                        big 1 !
                    end
                    v v @ radix @ * rot + !
                    digits digits @ 1 + !
                    prev 0 !
                else
                    drop 0 0 ret
                end
            end
            p p @ 1 + !
        end
        digits @ 0 == prev @ or if
            0 0 ret
        end
        radix @ 10 == d0 @ c@ '0' == and zero @ not and if
            0 0 ret
        end
        # (-2^63 .. 2^64 - 1)
        big @ neg @ v @ 0 < and v @ 1 63 shl != and or if
            ct-tb-n @
            with s in
                "[lexer-integer-out-of-range] integer literal '" tb-append tok @ tok-len @ tb-append
                "' does not fit in 64 bits (the range is -9223372036854775808 .. 18446744073709551615)" tb-append
                s @ tb-take str-text fail-tok
            end
        end
        neg @ if
            0 v @ -
        else
            v @
        end
        1
    end
end

# -- flag: the token is a decimal integer with a leading zero ("007",
# "-0_12"), which l2c does not take
word leading-zero?
    tok @ tok-len @ 0
    with p n i in
        n @ 0 > if
            p @ c@ '-' == p @ c@ '+' == or if
                i 1 !
            end
        end
        i @ n @ < if
            p @ i @ + c@ '0' != if
                0 ret
            end
        else
            0 ret
        end
        while i @ n @ < if p @ i @ + c@ '0' == else 0 end do
            i i @ 1 + !
        end
        i @ n @ < if
            p @ i @ + c@
            with c in
                c @ '1' < c @ '9' > or if
                    0 ret
                end
            end
        else
            0 ret
        end
        i i @ 1 + !
        while i @ n @ < do
            p @ i @ + c@
            with c in
                c @ '_' != c @ '0' < c @ '9' > or and if
                    0 ret
                end
            end
            i i @ 1 + !
        end
        1
    end
end

# -- flag: the character literal's body is one UTF-8 character, an escape
# of one character or \xHH
word char-literal-ok?
    tok @ 1 + tok-len @ 2 - 0
    with b n count in
        n @ 0 <= if
            0 ret
        end
        b @ c@ '\\' == if
            n @ 2 == if
                1 ret
            end
            n @ 4 == b @ 1 + c@ 'x' == and if
                b @ 2 + c@ digit-value 16 < b @ 3 + c@ digit-value 16 < and ret
            end
            0 ret
        end
        n @ for
            b @ n @ + r@ - c@ 0xc0 band 0x80 != if
                count count @ 1 + !
            end
        end
        count @ 1 ==
    end
end

# ---- Float literals --------------------------------------------------------
#
# A float literal is read as l2c reads it (strtod's decimal form, a '_'
# only between digits) and rounded correctly: its digits make a big integer
# M and its power of ten a big integer D (or a factor of M), and the
# quotient of M by D, scaled to 55 bits, is found exactly; what is left
# rounds it, half to even.

# b i -- the address of limb i
inline word limb 1 + 8 * + end

# b --: no leading zero limbs
word big-trim
    with b in
        while b @ @ 0 > if b @ b @ @ 1 - limb @ 0 == else 0 end do
            b @ b @ @ 1 - !
        end
    end
end

# b v --: b = v (below 2^32)
word big-set
    with b v in
        b @ 1 !
        b @ 0 limb v @ !
        b @ big-trim
    end
end

# b m a --: b = b * m + a (m and a below 2^31)
word big-mul-add
    0
    with b m carry i in
        while i @ b @ @ < do
            b @ i @ limb dup @ m @ * carry @ +
            dup 32 shr carry swap !
            0xffffffff band !
            i i @ 1 + !
        end
        carry @ 0 != if
            b @ b @ @ limb carry @ !
            b @ b @ @ 1 + !
        end
    end
end

# b k --: b = b * 2^k
word big-shl
    with b k in
        b @ big-trim
        b @ @ 0 == if
            ret
        end
        k @ 32 % 0 0
        with bits carry i in
            bits @ 0 > if
                while i @ b @ @ < do
                    b @ i @ limb dup @ bits @ shl carry @ bor
                    dup 32 shr carry swap !
                    0xffffffff band !
                    i i @ 1 + !
                end
                carry @ 0 != if
                    b @ b @ @ limb carry @ !
                    b @ b @ @ 1 + !
                end
            end
        end
        k @ 32 /
        with w in
            w @ 0 > if
                b @ @
                with i in
                    while i @ 0 > do
                        i i @ 1 - !
                        b @ i @ w @ + limb b @ i @ limb @ !
                    end
                end
                w @ for
                    b @ r@ 1 - limb 0 !
                end
                b @ b @ @ w @ + !
            end
        end
    end
end

# b -- n: the length of b in bits
word big-bits
    dup big-trim
    with b in
        b @ @ 0 == if
            0 ret
        end
        b @ @ 1 - 32 *
        b @ b @ @ 1 - limb @
        while dup 0 > do
            1 shr swap 1 + swap
        end
        drop
    end
end

# a b -- -1, 0 or 1: a compared with b
word big-cmp
    over big-trim dup big-trim
    with a b in
        a @ @ b @ @ < if -1 ret end
        a @ @ b @ @ > if 1 ret end
        a @ @
        with i in
            while i @ 0 > do
                i i @ 1 - !
                a @ i @ limb @ b @ i @ limb @
                with x y in
                    x @ y @ < if -1 ret end
                    x @ y @ > if 1 ret end
                end
            end
        end
        0
    end
end

# a b --: a = a - b (b not above a)
word big-sub
    0 0
    with a b borrow i in
        while i @ a @ @ < do
            a @ i @ limb @
            i @ b @ @ < if b @ i @ limb @ else 0 end -
            borrow @ -
            dup 0 < if
                1 32 shl + borrow 1 !
            else
                borrow 0 !
            end
            a @ i @ limb swap !
            i i @ 1 + !
        end
        a @ big-trim
    end
end

# negative digits scale ev --  bits: the double nearest to digits (the
# big integer at big-m) * 10^(scale + ev), with the sign
word float-bits
    with neg nsig scale ev in
        scale @ ev @ +
        0x7ff0000000000000
        with x inf in
            big-m big-bits 0 == if
                0
            else nsig @ x @ + 309 > if
                inf @
            else nsig @ x @ + -324 < if
                0
            else
                big-d 1 big-set
                x @ 0 > if
                    x @ for big-m 10 0 big-mul-add end
                end
                x @ 0 < if
                    0 x @ - for big-d 10 0 big-mul-add end
                end
                54 big-m big-bits big-d big-bits - -
                0 0
                with k q sticky in
                    k @ 0 > if
                        big-m k @ big-shl
                    else
                        big-d 0 k @ - big-shl
                    end
                    big-d 54 big-shl
                    55 for
                        q q @ 2 * !
                        big-m big-d big-cmp 0 >= if
                            big-m big-d big-sub
                            q q @ 1 + !
                        end
                        big-m 1 big-shl
                    end
                    sticky big-m big-bits 0 != !
                    q @ 1 54 shl >= if
                        sticky sticky @ q @ 1 band or !
                        q q @ 1 shr !
                        k k @ 1 - !
                    end
                    # (below the normal range: fewer bits)
                    k @ 1075 - 0 max
                    with sh in
                        sh @ 60 > if
                            sticky sticky @ q @ 0 != or !
                            q 0 !
                        else
                            sh @ for
                                sticky sticky @ q @ 1 band or !
                                q q @ 1 shr !
                            end
                        end
                        k k @ sh @ - !
                    end
                    q @ 1 shr 1076 k @ -
                    with m be in
                        q @ 1 band sticky @ m @ 1 band or and if
                            m m @ 1 + !
                        end
                        be @ 2047 >= if
                            inf @
                        else
                            be @ 1 - 52 shl m @ + inf @ min
                        end
                    end
                end
            end
            end
            end
        end
        neg @ if
            1 63 shl bor
        end
    end
end

# c -- flag
inline word digit? dup '0' >= swap '9' <= and end

# -- bits 1, or 0 0 when the token is not a float literal
word parse-float
    tok @ tok-len @ 0 0
    with p n i neg in
        n @ 0 == if
            0 0 ret
        end
        p @ c@ dup digit? over '-' == or over '+' == or swap '.' == or not if
            0 0 ret
        end
        big-m 0 !
        p @ c@ '-' == p @ c@ '+' == or if
            neg p @ c@ '-' == !
            i 1 !
        end
        0 0 0 0 0 0 0 0 0
        with point inexp eneg ev edig ndig nsig scale trunc in
            while i @ n @ < do
                p @ i @ + c@
                with c in
                    c @ digit? if
                        c @ '0' -
                        with d in
                            inexp @ if
                                ev @ 100000 < if
                                    ev ev @ 10 * d @ + !
                                end
                                edig edig @ 1 + !
                            else
                                ndig ndig @ 1 + !
                                nsig @ 800 < if
                                    nsig @ 0 > d @ 0 != or if
                                        nsig nsig @ 1 + !
                                    end
                                    big-m 10 d @ big-mul-add
                                    point @ if
                                        scale scale @ 1 - !
                                    end
                                else
                                    point @ not if
                                        scale scale @ 1 + !
                                    end
                                    d @ 0 != if
                                        trunc 1 !
                                    end
                                end
                            end
                        end
                    else c @ '_' == if
                        i @ 0 > i @ 1 + n @ < and if
                            p @ i @ + 1 - c@ digit? p @ i @ + 1 + c@ digit? and
                        else
                            0
                        end
                        not if
                            0 0 ret
                        end
                    else c @ '.' == point @ not and inexp @ not and if
                        point 1 !
                    else c @ 'e' == c @ 'E' == or inexp @ not and ndig @ 0 > and if
                        inexp 1 !
                        i @ 1 + n @ < if
                            p @ i @ + 1 + c@
                            with sg in
                                sg @ '-' == sg @ '+' == or if
                                    eneg sg @ '-' == !
                                    i i @ 1 + !
                                end
                            end
                        end
                    else
                        0 0 ret
                    end
                    end
                    end
                    end
                end
                i i @ 1 + !
            end
            ndig @ 0 == point @ inexp @ or not or inexp @ edig @ 0 == and or if
                0 0 ret
            end
            trunc @ if
                big-m 10 1 big-mul-add
                scale scale @ 1 - !
                nsig nsig @ 1 + !
            end
            neg @ nsig @ scale @ eneg @ if 0 ev @ - else ev @ end float-bits
            1
        end
    end
end

# c -- the byte of the escape \c (-1 when there is none)
word escape
    with c in
        c @ 'n' == if 10 ret end
        c @ 't' == if 9 ret end
        c @ 'r' == if 13 ret end
        c @ '0' == if 0 ret end
        c @ 'e' == if 27 ret end
        c @ '"' == if 34 ret end
        c @ '\\' == if 92 ret end
        -1
    end
end

# addr -- the code point of the UTF-8 character there
word utf8-value
    with p in
        p @ c@
        with c in
            c @ 0x80 < if
                c @ ret
            end
            c @ 0xe0 < if
                c @ 0x1f band 1
            else
                c @ 0xf0 < if
                    c @ 0x0f band 2
                else
                    c @ 0x07 band 3
                end
            end
            for
                6 shl p p @ 1 + ! p @ c@ 0x3f band bor
            end
        end
    end
end

# --: the character literal is not one character or one escape (l2c's
# tokenizer finds it: no context)
word char-error
    ct-tb-n @
    with s in
        "[lexer-invalid-char-literal] character literal " tb-append tok @ tok-len @ tb-pystr
        " must contain exactly one character or one escape" tb-append
        dg-noctx 1 !
        s @ tb-take str-text fail-tok
    end
end

# addr n char? --: the escape at addr (n bytes left) is none l2c takes (in a
# character literal or a string)
word escape-error
    1
    with a n ch k in
        while k @ n @ < a @ k @ + c@ 0xc0 band 0x80 == and do
            k k @ 1 + !
        end
        ct-tb-n @
        with s in
            ch @ if
                "[lexer-invalid-escape] unsupported char escape '\\" tb-append a @ k @ tb-append "' at " tb-append
            else
                "[lexer-invalid-escape] unsupported escape sequence '\\" tb-append a @ k @ tb-append
                "' in string literal at " tb-append
            end
            tb-tok-at
            s @ tb-take str-text fail-tok
        end
    end
end

# addr n --: the text as Python's repr shows a string
word tb-pystr
    0 0
    with a n sq dq in
        n @ for
            a @ r@ + 1 - c@
            dup '\'' == if sq 1 ! end
            '"' == if dq 1 ! end
        end
        sq @ dq @ not and if '"' else '\'' end
        with q in
            q @ tb-byte
            0
            with i in
                while i @ n @ < do
                    a @ i @ + c@
                    with c in
                        c @ '\\' == c @ q @ == or if
                            '\\' tb-byte c @ tb-byte
                        else
                            c @ 10 == if
                                "\\n" tb-append
                            else
                                c @ 9 == if
                                    "\\t" tb-append
                                else
                                    c @ tb-byte
                                end
                            end
                        end
                    end
                    i i @ 1 + !
                end
            end
            q @ tb-byte
        end
    end
end

# -- the value of the character literal
word char-value
    char-literal-ok? not if
        char-error
    end
    tok @ 1 + c@ '\\' != if
        tok @ 1 + utf8-value ret
    end
    tok @ 2 + c@
    with c in
        c @ 'x' == if
            tok @ 3 + c@ digit-value 16 * tok @ 4 + c@ digit-value + ret
        end
        c @ '\'' == if
            39 ret
        end
        c @ escape
        dup 0 < if
            tok @ 2 + tok-len @ 3 - 1 escape-error
        end
    end
end

# byte --
word pool-byte
    pool-free @ swap c!
    pool-free pool-free @ 1 + !
end

# addr n --
word pool-append
    with a n in
        n @ for
            a @ n @ + r@ - c@ pool-byte
        end
    end
end

# -- addr n: the string literal's bytes, NUL after them
word decode-string
    pool-free @ tok @ 1 + tok-len @ 2 -
    with start p n in
        while n @ 0 > do
            p @ c@
            dup '\\' == if
                drop
                p p @ 1 + ! n n @ 1 - !
                p @ c@ escape
                dup 0 < if
                    p @ n @ 0 escape-error
                end
            end
            pool-byte
            p p @ 1 + ! n n @ 1 - !
        end
        0 pool-byte
        start @ pool-free @ start @ - 1 -
    end
end

# ---- Tables ----------------------------------------------------------------

# name-addr name-len table count -- the last entry of that name, or -1
word find-in
    with a n table i in
        begin
            i i @ 1 - !
            i @ 0 < if
                -1 ret
            end
            i @ table @ entry dup @ swap 8 + @ a @ n @ s= if
                i @ ret
            end
        again
    end
end

word find-local
    tok @ tok-len @ locals nlocals @ find-in
    dup floor @ < if
        drop -1
    end
end

# The token as a word used before its definition.
word add-ref
    nrefs @ refs entry
    with e in
        e @ tok @ !
        e @ 8 + tok-len @ !
        e @ 16 + file @ !
        e @ 24 + tok-line @ !
        e @ 32 + tok-column !
        e @ 40 + cur-def @ !
        e @ 48 + 0 !
    end
    nrefs nrefs @ 1 + !
    tok @ tok-len @ call-add
end

# addr n --: a call of the name by the definition being parsed
word call-add
    cur-def @ 0 == if
        2drop ret
    end
    ncalls @ 24 * cl-tab +
    with a n c in
        c @ cur-def @ !
        c @ 8 + a @ !
        c @ 16 + n @ !
    end
    ncalls ncalls @ 1 + !
end

# a n b m limit -- distance: the optimal-string-alignment distance of the
# two (a swap of neighbours counts 1), limit + 1 once it is known to be
# more
inline word osa-rows 0x5e900000 end
word osa
    with a n b m lim in
        n @ m @ - dup 0 < if 0 swap - end lim @ > if
            lim @ 1 + ret
        end
        osa-rows osa-rows 0x8000 + osa-rows 0x10000 + -1
        with p2 p cr res in
            m @ 1 + for
                m @ 1 + r@ -
                with j in
                    p @ j @ 8 * + j @ !
                end
            end
            1
            with i in
                while i @ n @ <= res @ 0 < and do
                    cr @ i @ !
                    i @
                    with best in
                        1
                        with j in
                            while j @ m @ <= do
                                a @ i @ + 1 - c@ b @ j @ + 1 - c@ == if 0 else 1 end
                                with cost in
                                    p @ j @ 8 * + @ 1 +
                                    cr @ j @ 1 - 8 * + @ 1 + min
                                    p @ j @ 1 - 8 * + @ cost @ + min
                                    i @ 1 > j @ 1 > and if
                                        a @ i @ + 1 - c@ b @ j @ + 2 - c@ ==
                                        a @ i @ + 2 - c@ b @ j @ + 1 - c@ == and if
                                            p2 @ j @ 2 - 8 * + @ 1 + min
                                        end
                                    end
                                    dup cr @ j @ 8 * + swap !
                                    best @ min best swap !
                                end
                                j j @ 1 + !
                            end
                        end
                        best @ lim @ > if
                            res lim @ 1 + !
                        end
                    end
                    p2 @ p @ cr @
                    with t0 t1 t2 in
                        p2 t1 @ ! p t2 @ ! cr t0 @ !
                    end
                    i i @ 1 + !
                end
            end
            res @ 0 < if
                p @ m @ 8 * + @
            else
                res @
            end
        end
    end
end

# addr n --: "did you mean 'NAME'?", of the runtime word closest to the
# name (as l2c's did_you_mean: up to a third of its length away, 1 to 3
# edits, the first in byte order of the closest)
word did-you-mean
    with a n in
        n @ 3 / 1 max 3 min 0 0
        with lim best bn in
            lim @ 1 +
            with bd in
                0
                with i in
                    while i @ nwords @ < do
                        i @ 128 * dict +
                        with e in
                            # (as l2c: any word seen but a compile-only one; one
                            # only calling compile-time code is not)
                            e @ 80 + @ if
                                e @ 112 + @ 4 band if i @ 48 * taints + 40 + @ else 1 end
                            else 0 end
                            if e @ @ e @ 8 + @ a @ n @ s= not else 0 end
                            if e @ 8 + @ 2 >= if e @ @ c@ '_' == e @ @ 1 + c@ '_' == and not else 1 end else 0 end
                            if e @ @ e @ 8 + @ " " has-text? not else 0 end if
                                a @ n @ e @ @ e @ 8 + @ lim @ osa
                                with d in
                                    d @ bd @ < if 1 else
                                        d @ bd @ == bn @ 0 > and if
                                            e @ @ e @ 8 + @ best @ bn @ s<
                                        else 0 end
                                    end
                                    if
                                        best e @ @ ! bn e @ 8 + @ ! bd d @ !
                                    end
                                end
                            end
                        end
                        i i @ 1 + !
                    end
                end
                bd @ lim @ <= if
                    ct-tb-n @
                    with s in
                        "did you mean '" tb-append best @ bn @ tb-append "'?" tb-append
                        s @ tb-take str-text help+
                    end
                end
            end
        end
    end
end

# a n b m -- flag: the first before the second in byte order
word s<
    with a n b m in
        0
        with i in
            while i @ n @ < i @ m @ < and do
                a @ i @ + c@ b @ i @ + c@ != if
                    a @ i @ + c@ b @ i @ + c@ < ret
                end
                i i @ 1 + !
            end
            n @ m @ <
        end
    end
end

# --: the words main reaches marked (every word, without main, in a
# library, or with --no-dce)
word mark-reached
    reached nwords @ 0 fill-bytes
    "main" find-name
    with m in
        m @ 0 == opt-lib @ or no-dce @ or if
            reached nwords @ 1 fill-bytes ret
        end
        reached m @ dict - 128 / + 1 c!
        1
        with more in
            while more @ do
                more 0 !
                0
                with i in
                    while i @ ncalls @ < do
                        i @ 24 * cl-tab +
                        with c in
                            reached c @ @ dict - 128 / + c@ if
                                c @ 8 + @ c @ 16 + @ find-name
                                with t in
                                    t @ 0 != if
                                        reached t @ dict - 128 / + c@ not if
                                            reached t @ dict - 128 / + 1 c!
                                            more 1 !
                                        end
                                    end
                                end
                            end
                        end
                        i i @ 1 + !
                    end
                end
            end
        end
    end
end

# The words used and never defined: an error.
# The words main reaches that use a compile-only word: an error (l2c's,
# emitting them)
# --: an inline word calls itself (the token) in the word being defined:
# an error if the program runs that word (as l2c finds it, emitting it)
word irec-add
    cur-def @ 0 == if
        ret
    end
    cur-def @ dict - 128 / 48 * irecs +
    with t in
        t @ 40 + @ not if
            t @ tok @ ! t @ 8 + tok-len @ ! t @ 16 + file @ !
            t @ 24 + tok-line @ ! t @ 32 + tok-column ! t @ 40 + 1 !
        end
    end
end

# entry -- entry: the word emitted with it (an inline word's: a word the
# program runs that calls it, as l2c emits it there)
word emit-owner
    64
    with e k in
        while e @ 32 + @ 2 == k @ 0 > and do
            k k @ 1 - !
            # (a caller not inline first)
            0 0 0
            with j found cand in
                while j @ ncalls @ < found @ not and do
                    j @ 24 * cl-tab +
                    with c in
                        c @ 8 + @ c @ 16 + @ e @ @ e @ 8 + @ s=
                        c @ @ dup 0 != if dict - 128 / reached + c@ else drop 0 end and
                        c @ @ e @ != and if
                            c @ @ 32 + @ 2 != if
                                cand c @ @ ! found 1 !
                            else
                                cand @ 0 == if cand c @ @ ! end
                            end
                        end
                    end
                    j j @ 1 + !
                end
                cand @ 0 == if
                    k 0 !
                else
                    e cand @ !
                end
            end
        end
        e @
    end
end

word check-irecs
    0
    with i in
        while i @ nwords @ < do
            i @ 48 * irecs +
            with t in
                t @ 40 + @ if reached i @ + c@ else 0 end if
                    ct-tb-n @
                    with s in
                        dg-emit i @ 128 * dict + emit-owner !
                        dg-col t @ 32 + @ ! dg-len 1 ! dg-line t @ 24 + @ !
                        "[emission-inline-invalid] recursive inline word '" tb-append t @ @ t @ 8 + @ tb-append
                        "'" tb-append
                        s @ tb-take str-text 0 0 t @ 16 + @ t @ 24 + @ fail-at
                    end
                end
            end
            i i @ 1 + !
        end
    end
end

word check-taints
    0
    with i in
        while i @ nwords @ < do
            i @ 48 * taints +
            with t in
                t @ 40 + @ if reached i @ + c@ else 0 end if
                    t @ @ t @ 8 + @ find-name
                    with c in
                        c @ 0 == if 1 else c @ dict - 128 / 48 * taints + 40 + @ not end if
                            ct-tb-n @
                            with s in
                                dg-emit i @ 128 * dict + !
                                dg-col t @ 32 + @ ! dg-len 1 ! dg-line t @ 24 + @ !
                                "[emission-compile-only-word] word '" tb-append t @ @ t @ 8 + @ tb-append
                                "' is compile-time only and cannot be used at runtime" tb-append
                                s @ tb-take str-text 0 0 t @ 16 + @ t @ 24 + @ fail-at
                            end
                        end
                    end
                end
            end
            i i @ 1 + !
        end
    end
end

word check-refs
    mark-reached
    0
    with i in
        while i @ nrefs @ < do
            i @ refs entry
            with e in
                e @ 40 + @ dup 0 == if drop 1 else dict - 128 / reached + c@ end
                with rch in
                    e @ 48 + @ 2 == rch @ and if
                        dg-emit e @ 40 + @ !
                        dg-col e @ 32 + @ ! dg-len 1 ! dg-line e @ 24 + @ !
                        ct-tb-n @
                        with s in
                            "[emission-compile-only-word] word '" tb-append e @ @ e @ 8 + @ tb-append
                            "' is compile-time only and cannot be used at runtime" tb-append
                            s @ tb-take str-text 0 0 e @ 16 + @ e @ 24 + @ fail-at
                        end
                    end
                    # (a const or macro named before its definition, or by
                    # a pointer: an unknown word, as l2c finds it)
                    e @ @ e @ 8 + @ find-name
                    dup 0 != if
                        32 + @ dup 1 == swap 5 == or e @ 48 + @ 1 == or
                    else
                        drop 1
                    end
                    rch @ and if
                        e @ ref-unknown
                    end
                end
            end
            i i @ 1 + !
        end
    end
end

# ---- Words -----------------------------------------------------------------
#
# A dictionary entry: the name and its length; an :asm body to copy where
# it is called (address, length); the kind (0 a word, 1 a const, 2 an
# inline word, 3 one being copied, 4 a const being read, 5 a macro, 6 a
# compile-time word) and its token, body or text (address and length, or
# address, line, file, or address, length, parameters); at 64 the next
# entry of its hash chain; its priority; whether it is the definition of
# its name that is seen; the place of its label in the output (-1: none);
# and how many definitions of its name came before it.
#
# As in l2c, a definition is seen from its end on (its own body sees the
# name's earlier meaning), and of the definitions of a name the one of the
# highest priority is seen, the newest of them on a tie.  Calls name the
# word's label, and at the end the labels of the definitions not seen are
# renamed: every call goes to the one seen, as l2c resolves calls when the
# whole program is read.

# addr n -- the address of the name's hash chain
word bucket
    with a n in
        0
        n @ for
            31 * a @ n @ + r@ - c@ +
        end
        0xffff band 8 * buckets +
    end
end

# addr n -- entry: the definition of that name that is seen (0: none)
word find-name
    over over bucket @
    with a n e in
        begin
            e @ 0 == if
                0 ret
            end
            e @ 80 + @ if
                e @ @ e @ 8 + @ a @ n @ s= if
                    e @ ret
                end
            end
            e e @ 64 + @ !
        again
    end
end

word find-word tok @ tok-len @ find-name end

# -- entry: the token as a new definition, not seen yet
word add-word
    nwords @ 128 * dict +
    tok @ tok-len @ bucket
    with e b in
        e @ tok @ !
        e @ 8 + tok-len @ !
        e @ 64 + b @ @ !
        b @ e @ !
        e @ 72 + prio @ !
        prio 0 ! prio-set 0 !
        e @ 88 + -1 !
        0 e @ 64 + @
        with count p in
            while p @ 0 != do
                p @ @ p @ 8 + @ tok @ tok-len @ s= if
                    count count @ 1 + !
                end
                p p @ 64 + @ !
            end
            e @ 96 + count @ !
        end
        nwords nwords @ 1 + !
        e @ lw-note
        e @
    end
end

# entry -- flag: an extern's (flag 0x20000)
word extern?
    dup 32 + @ 7 == swap 112 + @ 0x20000 band 0 != or
end

# entry --: a definition compile-time code made: the next of its name
# replaces it without a notice (flag 0x10000)
word quiet-def
    112 + dup @ 0x10000 bor !
end

# addr n --: a notice ("[warn] TEXT" or "[note] TEXT", a newline after) on
# stderr, or as a record
word notice-out
    with a n in
        opt-dfmt @ if
            a @ 7 "[warn] " s= if "warning" else "note" end
            a @ 7 + n @ 8 - notice-record
        else
            2 a @ n @ write-all
        end
    end
end

# old new --: a definition of a name defined before, told (as l2c tells it)
word shadow-notice
    ct-tb-n @
    with old e s in
        e @ 72 + @ old @ 72 + @
        with now before in
            # (none for a definition compile-time code made or gave a body,
            # a cimport'd extern under a word, an extern declared again)
            old @ 112 + @ e @ 112 + @ bor 0x10000 band tail-quiet @ or if
                ret
            end
            now @ before @ < if e @ else now @ before @ > if old @ else 0 end end
            with lo in
                lo @ if
                    lo @ extern? lo @ 72 + @ 0 < and if
                        ret
                    end
                else
                    old @ extern? e @ extern? and if
                        ret
                    end
                end
            end
            now @ before @ > if
                "[note] word " tb-append e @ @ e @ 8 + @ tb-append ": using priority " tb-append
                now @ tb-dec " over " tb-append before @ tb-dec
            else now @ before @ < if
                "[note] word " tb-append e @ @ e @ 8 + @ tb-append ": priority " tb-append
                now @ tb-dec " is below the selected priority " tb-append before @ tb-dec
                "; retained as a shadowed candidate" tb-append
            else warn-redef @ opt-werror @ or if
                # (-W redefine, --Werror: a diagnostic at the definition's
                # end, the token)
                "redefining word " tb-append e @ @ e @ 8 + @ tb-append " (priority " tb-append
                now @ tb-dec ")" tb-append
                s @ tb-take str-text
                rd-tok @ if rd-line @ rd-tok @ col-of rd-len @ else tok-line @ tok-column tok-len @ end
                with ma mn l c n in
                    "redefine" ma @ mn @ file @ l @ c @ n @ lint-report
                end
                rd-tok 0 !
                ret
            else
                "[warn] redefining word " tb-append e @ @ e @ 8 + @ tb-append " (priority " tb-append
                now @ tb-dec ")" tb-append
            end end end
            '\n' tb-byte
            ct-tb s @ + ct-tb-n @ s @ - notice-out
            ct-tb-n s @ !
        end
    end
end

# entry --: the definition seen from now on, unless one of a higher
# priority is
word publish
    with e in
        e @ @ e @ 8 + @ find-name
        with old in
            old @ 0 != if
                old @ e @ shadow-notice
            end
            old @ 0 != if
                old @ 72 + @ e @ 72 + @ > if
                    ret
                end
                old @ 80 + 0 !
            end
            e @ 80 + 1 !
        end
    end
end

# entry --: the definition's label
word put-def-label
    with e in
        e @ 88 + on @ !
        e @ @ e @ 8 + @ put-name ":" say
    end
end

# The labels of the definitions not seen: w_ becomes R and a letter for
# each earlier definition of the name.
word rename-labels
    nwords @ for
        nwords @ r@ - 128 * dict +
        with e in
            # (a definition renamed by compile-time code: its label too)
            e @ 88 + @ 0 >= e @ 80 + @ not e @ 112 + @ 64 band or and if
                e @ 96 + @
                with k in
                    k @ 52 >= if
                        "too many definitions of a name" die
                    end
                    obuf @ e @ 88 + @ +
                    dup 'R' c!
                    1 + k @ 26 < if
                        k @ 'a' +
                    else
                        k @ 'A' + 26 -
                    end
                    c!
                end
            end
        end
    end
end

# ---- Code ------------------------------------------------------------------

word new-label labels @ dup 1 + labels swap ! end

word put-label "L" type put-dec end

word def-label put-label ":" say end

word jump "    jmp " type put-label nl end

# A push of rax right before is taken back instead (rax holds the value).
word pop-rax
    on @ pushed @ == if
        unpush
    else
        "    mov rax, [r12]" say
        "    add r12, 8" say
    end
end

word push-rax
    push-at on @ !
    "    sub r12, 8" say
    "    mov [r12], rax" say
    pushed on @ !
end

# label --: pop, and to the label when it was 0
word branch
    pop-rax
    "    test rax, rax" say
    "    jz " type put-label nl
end

# c -- flag
word alnum?
    with c in
        c @ '0' >= c @ '9' <= and
        c @ 'a' >= c @ 'z' <= and or
        c @ 'A' >= c @ 'Z' <= and or
    end
end

# extra -- flag: the token can name a local or a const: a letter or _, then
# letters, digits, _ and the extra byte (any byte of a UTF-8 sequence
# counting as a letter)
word name?
    tok @ c@ dup alnum? swap '_' == or tok @ c@ 0x7f > or
    tok @ c@ digit-value 10 < not and
    swap
    with extra in
        tok-len @ for
            tok @ tok-len @ + r@ - c@
            with c in
                c @ alnum? c @ '_' == or c @ 0x7f > or c @ extra @ == or and
            end
        end
    end
end

# addr n --: a word's label, w_ and its name: letters and digits as they
# are, _ as __, any other byte as _ and its two hex digits
word put-name "w_" type put-mangled end

# addr n --: the name in a label, as l2c writes it: letters, digits and _
# as they are, another byte as _ and its two hex digits, _ before a digit
# that starts it, a for no name
word put-mangled
    with a n in
        n @ 0 == if
            "a" type ret
        end
        a @ c@ dup '0' >= swap '9' <= and if
            "_" type
        end
        n @ for
            a @ n @ + r@ - c@
            with c in
                c @ alnum? c @ '_' == or if
                    c @ emit
                else
                    '_' emit c @ 4 shr hex-digit emit c @ 15 band hex-digit emit
                end
            end
        end
    end
end

# value --
word push-value
    lit-val over !
    lit-at on @ !
    "    mov rax, " type put-hex nl
    push-rax
    lit-end on @ !
end

word push-string decode-string push-bytes end

# addr n --: a string of those bytes (a NUL after them)
word push-bytes
    over over string-index
    "    lea rax, [rel S" type put-dec "]" say
    push-rax
    push-value drop
end

# addr n -- k: the string's label number, S<k> (its bytes, a NUL after
# them, are written once)
word string-index
    with a n in
        nstrings @
        with k in
            begin
                k k @ 1 - !
                k @ 0 < if
                    break
                end
                k @ strings entry dup @ swap 8 + @ a @ n @ s= if
                    break
                end
            again
            k @ 0 < if
                nstrings @ strings entry
                dup a @ ! 8 + n @ !
                k nstrings @ !
                nstrings nstrings @ 1 + !
            end
            k @
        end
    end
end

# n --: leave n with frames
word unwind
    for
        "    mov r13, rbp" say
        "    mov rbp, [r13]" say
        "    add r13, 8" say
    end
end

# i --: the address of local i
word push-local
    locals entry
    with e in
        wdepth @ e @ 16 + @ -
        dup 0 == if
            drop
            "    lea rax, [rbp - " type
        else
            "    mov rax, rbp" say
            for
                "    mov rax, [rax]" say
            end
            "    lea rax, [rax - " type
        end
        e @ 24 + @ 1 + 8 * put-dec "]" say
        push-rax
    end
end

# addr end -- the end of the line at addr (its newline, or end)
word line-end
    with p e in
        while p @ e @ < if p @ c@ '\n' != else 0 end do
            p p @ 1 + !
        end
        p @
    end
end

# start end -- start' end': without the white space around
word trim
    with s e in
        while s @ e @ < if s @ c@ 33 < else 0 end do
            s s @ 1 + !
        end
        while e @ s @ > if e @ 1 - c@ 33 < else 0 end do
            e e @ 1 - !
        end
        s @ e @
    end
end

# start end -- flag (for a trimmed line)
word ret-line? over - "ret" s= end

word has-rsp?
    with s e in
        0
        while s @ 3 + e @ <= do
            s @ "rsp" drop 3 mem= or
            s s @ 1 + !
        end
    end
end

# start end -- flag: the line starts with a label
word label?
    with s e in
        while s @ e @ < if s @ c@ 32 > else 0 end do
            s @ c@ ':' == if
                1 ret
            end
            s s @ 1 + !
        end
        0
    end
end

# addr n -- flag: an :asm body copied where it is called, as l2c's: up to
# 8 lines of code, without labels, rsp, or a ret before its end
word inlinable?
    over + 0 0
    with p e count rets in
        while p @ e @ < do
            p @ e @ line-end
            with q in
                p @ q @ trim
                with s t in
                    t @ s @ > if
                        s @ t @ ret-line? if
                            rets rets @ 1 + !
                        else
                            rets @ 0 > if
                                0 ret
                            end
                            s @ t @ label? s @ t @ has-rsp? or if
                                0 ret
                            end
                            count count @ 1 + !
                            count @ 8 > if
                                0 ret
                            end
                        end
                    end
                end
                p q @ 1 + !
            end
        end
        1
    end
end

# p e -- s t next: the first line from p on that is not blank, trimmed,
# and where the line after it starts (s = t = next = e when there is none)
word code-line
    with p e in
        begin
            p @ e @ >= if
                e @ e @ e @ ret
            end
            p @ p @ e @ line-end
            with q in
                q @ trim
                over over < if
                    q @ e @ < if
                        q @ 1 +
                    else
                        e @
                    end
                    ret
                end
                drop drop
                p q @ 1 + !
            end
        again
    end
end

# addr n -- addr' n' flag: whether the body's first two lines pop the top
# into rax (addr' n': the rest of it, when they do)
word pops-first?
    over +
    with a e in
        a @ e @ code-line
        with s t q in
            s @ t @ over - "mov rax, [r12]" s= if
                q @ e @ code-line
                with s2 t2 q2 in
                    s2 @ t2 @ over - "add r12, 8" s= if
                        q2 @ e @ over - 1 ret
                    end
                end
            end
        end
        a @ e @ over - 0
    end
end

# The push just emitted taken back.
word unpush
    on push-at @ !
    pushed -1 !
end

# addr n --: the body's lines, but blank ones and ret
word inline-body
    on @ pushed @ == if
        pops-first? if
            unpush
        end
    end
    over +
    with p e in
        while p @ e @ < do
            p @ e @ line-end
            with q in
                p @ q @ trim
                over over < if
                    over over ret-line? not if
                        p @ q @ p @ - say
                    end
                end
                drop drop
                p q @ 1 + !
            end
        end
    end
end

# entry --: an inline word's body compiled here, where its definition is
# (the caller's locals and loops hidden from it)
word expand-inline
    with e in
        e @ 32 + @ 3 == if
            irec-add ret
        end
        e @ 32 + 3 !
        cur @ src-end @ lineno @ file @ brk @ floor @ mfloor @ ctl-base @ regular @
        def-cur @ def-end @ def-line @ def-depth @ rw-off @ lab-x @ lab-n @ lab-floor @
        with oc oe ol of ob ofl omf ocb oreg odc ode odl odd orw olx oln olf in
            e @ 104 + @ dup if rw-for-record else drop end
            lab-x new-label 1 + ! lab-floor lab-n @ !
            mfloor mdepth @ !
            ctl-base ctl-n @ !
            cur e @ 40 + @ !
            lineno e @ 48 + @ !
            file e @ 56 + @ !
            src-end file @ 32 + @ !
            brk -1 !
            floor nlocals @ !
            check-regular
            -1 0 0 block-body expect-end
            cur oc @ ! src-end oe @ ! lineno ol @ ! file of @ ! brk ob @ ! floor ofl @ ! mfloor omf @ !
            e @ lab-check
            ctl-base ocb @ ! regular oreg @ ! rw-off orw @ !
            lab-x olx @ ! lab-n oln @ ! lab-floor olf @ !
            def-cur odc @ ! def-end ode @ ! def-line odl @ ! def-depth odd @ !
        end
        e @ 32 + 2 !
    end
end

# entry --: a call of the word (or what stands for it)
word call-entry
    with e in
        e @ @ e @ 8 + @ call-add
        # (a tail jump leaves the word unchecked, as in l2c)
        rs-on @ if
            e @ @ e @ 8 + @ "jmp" s= if
                "    lea rsp, [rsp + 8]" say
            end
        end
        # (a pack's word: the program needs it seen at the end; a macro or
        # constant is expanded here)
        e @ own-of @ if
            e @ 32 + @ dup 1 != swap 5 != and if
                add-ref
            end
        end
        e @ 32 + @
        with kind in
            kind @ 4 == if
                # (l2c expands it until its depth limit)
                ct-tb-n @
                with s in
                    exp-limit @ dup 0 == if drop 256 end
                    with lim in
                        "[macro-expansion-limit] expansion depth limit (" tb-append lim @ tb-dec
                        ") exceeded while expanding '" tb-append
                        e @ @ e @ 8 + @ tb-append "'" tb-append
                        s @ tb-take str-text
                        ct-tb-n @
                        with s2 in
                            "during macro expansion depth " tb-append lim @ tb-dec
                            s2 @ tb-take str-text dg-xn swap ! dg-xa swap !
                        end
                    end
                    dg-col e @ 40 + @ col-of ! dg-len 1 ! dg-line e @ 56 + @ 40 shr !
                    0 0 e @ 56 + @ 0xffffffffff band dg-line @ fail-at
                end
            end
            kind @ 1 == if
                e @ 32 + 4 !
                tok e @ 40 + @ !
                tok-len e @ 48 + @ !
                e @ lg-const
                lg-mute lg-mute @ 1 + !
                compile-token
                lg-mute lg-mute @ 1 - !
                e @ 32 + 1 !
                ret
            end
            kind @ 5 == if
                e @ expand-macro ret
            end
            kind @ 6 == if
                e @ ct-use ret
            end
            kind @ 7 == if
                e @ put-extern-call ret
            end
            kind @ 2 >= if
                lg-mute lg-mute @ 1 + !
                e @ expand-inline
                lg-mute lg-mute @ 1 - !
                ret
            end
        end
        e @ 16 + @ 0 != if
            e @ 16 + @ e @ 24 + @ inline-body ret
        end
        opt-leak @ if e @ 112 + @ 16 band e @ 88 + @ 0 >= and else 0 end if
            "    call LA" type e @ dict - 128 / put-dec nl ret
        end
        "    call " type e @ @ e @ 8 + @ put-name nl
    end
end

# here: the token's place, as "file:line:column" (the file's name without
# its directory, the column from 0)
word put-here
    pool-free @ file @
    with start f in
        f @ @ f @ 8 + @ over over dir-length
        with a n d in
            a @ d @ + n @ d @ - pool-append
        end
        ':' pool-byte
        tok-line @ pool-dec
        ':' pool-byte
        tok @ f @ 40 + @ >= tok @ f @ 32 + @ < and if
            tok @
            while dup f @ 40 + @ > if dup 1 - c@ '\n' != else 0 end do
                1 -
            end
            tok @ swap -
        else
            0
        end
        pool-dec
        0 pool-byte
        start @ pool-free @ start @ - 1 - push-bytes
    end
end

# n --: in decimal, into the pool
word pool-dec
    dup 9 > if
        dup 10 / pool-dec
    end
    10 % '0' + pool-byte
end

# flag --: the pointer (the token, after its &) an error where main reaches
# it (1 an unknown word, 2 a compile-only one)
word ptr-ref
    add-ref
    nrefs @ 1 - refs entry
    with f e in
        e @ 32 + dup @ 1 - !
        e @ 48 + f @ !
    end
end

word word-pointer
    tok tok @ 1 + !
    tok-len tok-len @ 1 - !
    find-word
    dup 0 == if
        drop add-ref
        # (at the &)
        nrefs @ 1 - refs entry 32 + dup @ 1 - !
    else
        dup @ over 8 + @ call-add
        dup 32 + @
        with e k in
            # (as l2c: a const's or macro's address is an unknown word, a
            # compile-only word's an error, where the program would take it)
            k @ 1 == k @ 4 == or k @ 5 == or if
                1 ptr-ref
            else
                k @ 6 == if
                    e @ 112 + @ 1 band if
                        "a const, macro or compile-time word has no address" fail-tok
                    end
                    e @ dict - 128 / 48 * taints + 40 + @ not if
                        2 ptr-ref
                    end
                end
            end
        end
    end
    "    lea rax, [rel " type tok @ tok-len @ put-name "]" say
    push-rax
end

# ---- Blocks ----------------------------------------------------------------
#
# compile-body compiles tokens up to the one that ends them and gives which
# it was: 0 end, 1 else, 2 do, 3 again, 4 the file's end, 5 the [ of a
# match clause, 6 =>.

# --: the file ended in a definition: what l2c reports (a `with` without
# its `end` at the `with`; else the definition, and any blocks open in it,
# at the last token)
word eof-errors
    ctl-base @ 1 +
    with i in
        while i @ ctl-n @ < do
            i @ 48 * ctl-fr + 8 + @ 4 == if
                i @ 48 * ctl-fr + 32 + @ 16 * wpos +
                with w in
                    ctl-n i @ !
                    dg-col w @ 8 + @ ! dg-len 4 ! dg-line w @ @ !
                    "[parser-with-invalid] unterminated 'with' block (missing 'end')" 0 0 ltok-file @ w @ @
                    dg-error 2drop dg-finish
                end
            end
            i i @ 1 + !
        end
    end
    ltok-file @ 0 == if
        "unclosed definition at EOF" fail
    end
    # (published to compiler.error's handlers, as terminal: one failing is
    # reported after it)
    ltok-at 2drop 2drop
    rec-f ltok-file @ ! rec-ln ltok-line @ !
    "unclosed definition at EOF" ct-str 1 "parser-definition-unclosed" "parser_error" rec-terminal
    rec-f 0 !
    "unclosed definition at EOF" ltok-at dg-error 2drop
    ctl-n @ ctl-base @ 1 + > lst-n @ 0 > or if
        "[parser-control-unclosed] unclosed control structure at EOF" ltok-at dg-error 2drop
    end
    dg-finish
end

# ending wanted --: the ending a block wanted (its frame, just closed, at
# ctl-n)
word expect
    with ending wanted in
        ending @ wanted @ == if
            ret
        end
        ctl-n ctl-n @ 1 + !
        ending @ 4 == if
            eof-errors
        end
        ending @ 0 == if
            wanted @ 2 == if
                "[parser-control-mismatch] 'while' loop has no 'do': write 'while <condition> do <body> end'" fail-tok
            end
            wanted @ 3 == if
                "[parser-control-mismatch] 'begin' loops close with 'again', not 'end'" fail-tok
            end
            wanted @ 6 == if
                "[match-pattern-invalid] a match guard ('when') has no '=>'" fail-tok
            end
        end
        ending @ 1 == if
            "'if'" control-error
        end
        ending @ 2 == if
            "'while'" control-error
        end
        ending @ 3 == if
            "'begin'" control-error
        end
        "unexpected" fail-tok
    end
end

# wanted-addr wanted-n --: the token, a keyword continuing a block, is not
# in a block of its kind: the innermost open (as l2c's, a with block's only
# when it is the innermost)
word control-error
    ctl-n @ 1 - ct-tb-n @
    with wa wn i s in
        i @ 48 * ctl-fr + 8 + @ 4 != if
            while i @ 0 >= if i @ 48 * ctl-fr + 8 + @ 4 == else 0 end do
                i i @ 1 - !
            end
        end
        i @ 0 < if 1 else i @ 16 * ctl + @ 0 == end if
            "[parser-control-underflow] '" tb-append tok @ tok-len @ tb-append "' without a matching " tb-append
            wa @ wn @ tb-append
            s @ tb-take str-text fail-tok
        end
        "[parser-control-mismatch] '" tb-append tok @ tok-len @ tb-append "' needs an open " tb-append
        wa @ wn @ tb-append ", but the innermost open block is '" tb-append
        i @ 48 * ctl-fr + 8 + @
        match
            [1] => "do" [6] => "while" [2] => "for" [3] => "begin" [4] => "with" [5] => "match"
            [_] =>
                i @ 16 * ctl + 8 + @ drop
                i @ 48 * ctl-fr + 16 + @ -1 == if "if" else "else" end
        end
        tb-append "' (opened at " tb-append
        i @ 48 * ctl-fr + 24 + @ tb-dec ":" tb-append i @ 48 * ctl-fr + 40 + @ tb-dec ")" tb-append
        s @ tb-take str-text fail-tok
    end
end

word expect-end 0 expect end

# continue-label break-label ending --: a loop's body, break and continue
# going to the labels
word loop-body
    cont @ brk @ loop-depth @ loop-ctl @
    with c b ending oc ob od olc in
        cont c @ ! brk b @ ! loop-depth wdepth @ ! loop-ctl ctl-n @ !
        -1 ending @ 3 == if 3 else 2 end 0 block-body ending @ expect
        cont oc @ ! brk ob @ ! loop-depth od @ ! loop-ctl olc @ !
    end
end

# merged --: an if, merged into an else-chain or not
word compile-if
    new-label
    with merged no in
        4 no @ lg-lab
        no @ branch
        -1 1 merged @ block-body
        dup 1 == if
            drop
            new-label
            with done in
                5 done @ lg-lab 6 no @ lg-lab
                done @ jump
                no @ def-label
                tok-line @ 1 merged @ block-body expect-end
                done @ merged @ lg-if-end
                done @ def-label
            end
        else
            expect-end
            6 no @ lg-lab
            no @ def-label
        end
    end
end

word compile-while
    new-label new-label tok-line @ tok-column
    lg-fo @
    with top done wl wc ofo in
        6 top @ lg-lab
        top @ def-label
        blk-type 6 !
        -1 2 0 block-body 2 expect
        4 done @ lg-lab
        done @ branch
        blk-type 1 !
        open-line wl @ ! open-col wc @ !
        lg-fo -1 !
        top @ done @ 0 loop-body
        lg-fo ofo @ !
        5 top @ lg-lab 6 done @ lg-lab
        top @ jump
        done @ def-label
    end
end

# The count on the return stack, from N down to 1.
word compile-for
    new-label new-label new-label new-label
    lg-fo @ lg-fb @ lg-fc @
    with top next out done ofo ofb ofc in
        7 top @ lg-lab
        lg-fo out @ ! lg-fb 0 ! lg-fc 0 !
        pop-rax
        "    cmp rax, 0" say
        "    jle " type done @ put-label nl
        "    sub r13, 8" say
        "    mov [r13], rax" say
        top @ def-label
        blk-type 2 !
        next @ out @ 0 loop-body
        lg-fc @ if 6 next @ lg-lab end
        8 top @ lg-lab
        lg-fb @ if 6 out @ lg-lab end
        lg-fo ofo @ ! lg-fb ofb @ ! lg-fc ofc @ !
        next @ def-label
        "    dec qword [r13]" say
        "    jg " type top @ put-label nl
        out @ def-label
        "    add r13, 8" say
        done @ def-label
    end
end

word compile-begin
    new-label new-label
    lg-fo @
    with top done ofo in
        6 top @ lg-lab
        top @ def-label
        blk-type 3 !
        lg-fo -1 !
        top @ done @ 3 loop-body
        lg-fo ofo @ !
        5 top @ lg-lab 6 done @ lg-lab
        top @ jump
        done @ def-label
    end
end

# label --: to a loop's label, leaving the with frames opened inside it
word loop-jump
    brk @ 0 < if
        ct-tb-n @
        with s in
            "[parser-loop-control-outside-loop] '" tb-append tok @ tok-len @ tb-append "' outside a loop at " tb-append
            tb-tok-at s @ tb-take str-text fail
        end
    end
    wdepth @ loop-depth @ - unwind
    jump
end

# -- flag: the token is a name with does not take (as l2c)
word with-reserved?
    tok @ tok-len @
    with a n in
        a @ n @ "end" s= a @ n @ "if" s= or a @ n @ "else" s= or a @ n @ "do" s= or
        a @ n @ "while" s= or a @ n @ "for" s= or a @ n @ "begin" s= or a @ n @ "again" s= or
        a @ n @ "with" s= or a @ n @ "match" s= or a @ n @ "word" s= or a @ n @ "struct" s= or
        a @ n @ "cstruct" s= or a @ n @ "cunion" s= or a @ n @ "ret" s= or a @ n @ "jmp" s= or
        a @ n @ "break" s= or a @ n @ "continue" s= or
    end
end

# The frame: the old rbp, then a cell for each name, the last name's
# taking the top of the stack.
# The `with` scan's state, by block depth: the line of an `else` there (-1
# none), whether the block is a `begin`, whether an `if`, and the `if`s an
# else-chain continued there
inline word ws-else wpos 0x1000 + end
inline word ws-begin wpos 0x2000 + end
inline word ws-isif wpos 0x3000 + end
inline word ws-links wpos 0x4000 + end
inline word fe-else wpos 0x5000 + end
inline word ws-slot wpos 0x6000 + end

# in-def -- n: the `end`s from the next token on that close blocks opened
# before it (as l2c counts them: up to a definition at a line's start)
word ws-free-ends
    cur @ src-end @ lineno @ mdepth @ tok @ tok-len @ tok-line @ 0 0
    with indef c e l d t n tl depth free in
        fe-else -1 !
        begin
            token
            tok-len @ 0 == if
                break
            end
            indef @ tok-column 1 == and if
                "word" tok= ":asm" tok= or ":py" tok= or "extern" tok= or "inline" tok= or if
                    break
                end
            end
            "end" tok= if
                depth @ 8 * fe-else + -1 !
                depth @ if depth depth @ 1 - ! else free free @ 1 + ! end
                continue
            end
            "if" tok= if
                depth @ 8 * fe-else + @ tok-line @ != if
                    depth depth @ 1 + ! depth @ 8 * fe-else + -1 !
                end
                continue
            end
            "else" tok= if
                depth @ 8 * fe-else + tok-line @ !
                continue
            end
            "match" tok= "word" tok= or "with" tok= or "for" tok= or "while" tok= or if
                depth depth @ 1 + ! depth @ 8 * fe-else + -1 !
                continue
            end
            ";" tok= cur-mac-n @ 0 > and depth @ 0 == and if
                break
            end
        again
        cur c @ ! src-end e @ ! lineno l @ ! mdepth d @ !
        tok t @ ! tok-len n @ ! tok-line tl @ !
        free @
    end
end

# depth-addr begins-addr --: the block at the scan's depth closed (its
# state dropped)
word ws-pop
    with da ba in
        da @ @ 8 * ws-else + -1 !
        da @ @ 0 > if
            ba @ ba @ @ da @ @ 8 * ws-begin + @ - !
            da @ da @ @ 1 - !
        end
    end
end

# line column --: the `with` there (its names read) has its `end` ahead,
# as l2c looks for it before reading its block (else its error, at the
# `with`): blocks opened after it are closed by theirs (an `if` on the line
# of an `else` goes on that block; an `end` with fewer after it than the
# blocks open need closes the `if`s first), a struct's `end` its own
word with-end-check
    cur @ src-end @ lineno @ mdepth @ tok @ tok-len @ tok-line @ 0 0 0 0 0 cur-mac-n @ 0 ==
    with wl wc c e l d t n tl depth begins lists found outside indef in
        # (the blocks open around it, but `begin` loops, and its lists)
        ctl-base @ 1 +
        with i in
            while i @ ctl-n @ < do
                i @ 48 * ctl-fr + 8 + @ 3 != if
                    outside outside @ 1 + !
                end
                i i @ 1 + !
            end
        end
        outside outside @ lst-n @ + !
        ws-else -1 ! ws-links 0 !
        begin
            token
            tok-len @ 0 == if
                break
            end
            "[" tok= if
                lists lists @ 1 + !
            end
            "]" tok= lists @ 0 > and if
                lists lists @ 1 - !
            end
            "end" tok= if
                # (one in a list: the parser's error, where it reads it)
                depth @ 0 == lists @ 0 > or if
                    found 1 ! break
                end
                indef @ ws-free-ends indef @ -
                with later in
                    outside @ 1 + depth @ + begins @ - 1 - later @ - 0
                    with missing closed in
                        while missing @ 0 > if depth @ 0 > if depth @ 8 * ws-isif + @ else 0 end else 0 end do
                            depth @ 8 * ws-links + 0 !
                            depth begins ws-pop
                            missing missing @ 1 - ! closed closed @ 1 + !
                        end
                        closed @ depth @ 0 == and if
                            found 1 ! break
                        end
                    end
                end
                depth @ 0 > if depth @ 8 * ws-links + @ else 0 end
                with linked in
                    depth @ 8 * ws-links + 0 !
                    depth begins ws-pop
                    linked @ if
                        indef @ ws-free-ends 1 - indef @ - outside @ depth @ + begins @ - -
                        linked @ min
                        for
                            depth depth @ 1 + !
                            depth @ 8 * ws-isif + 1 ! depth @ 8 * ws-begin + 0 !
                            depth @ 8 * ws-else + -1 ! depth @ 8 * ws-links + 0 !
                        end
                    end
                end
                continue
            end
            "if" tok= if
                depth @ 8 * ws-else + @ tok-line @ == if
                    depth @ 0 > if
                        depth @ 8 * ws-links + dup @ 1 + !
                    end
                else
                    depth depth @ 1 + !
                    depth @ 8 * ws-else + -1 ! depth @ 8 * ws-begin + 0 !
                    depth @ 8 * ws-isif + 1 ! depth @ 8 * ws-links + 0 !
                end
                continue
            end
            "else" tok= if
                depth @ 8 * ws-else + tok-line @ !
                continue
            end
            "again" tok= if
                depth begins ws-pop
                continue
            end
            "match" tok= "word" tok= or "with" tok= or "for" tok= or "while" tok= or "begin" tok= or
            "struct" tok= or "cstruct" tok= or "cunion" tok= or if
                depth depth @ 1 + !
                "begin" tok= if 1 else 0 end
                with b in
                    depth @ 8 * ws-else + -1 ! depth @ 8 * ws-begin + b @ !
                    depth @ 8 * ws-isif + 0 ! depth @ 8 * ws-links + 0 !
                    begins begins @ b @ + !
                end
                "with" tok= if
                    # (its names, up to its `in` or a reserved word)
                    begin
                        ws-slot lex-save
                        token
                        tok-len @ 0 == "in" tok= or if
                            ws-slot lex-load break
                        end
                        with-reserved? if
                            ws-slot lex-load break
                        end
                    again
                else
                    "struct" tok= "cstruct" tok= or "cunion" tok= or if
                        token
                    end
                end
            end
        again
        cur c @ ! src-end e @ ! lineno l @ ! mdepth d @ !
        tok t @ ! tok-len n @ ! tok-line tl @ !
        found @ not if
            dg-col wc @ ! dg-len 4 ! dg-line wl @ !
            "[parser-with-invalid] unterminated 'with' block (missing 'end')" 0 0 file @ wl @
            dg-error 2drop dg-finish
        end
    end
end

word compile-with
    0 tok-line @ tok-column
    with n wl wc in
        begin
            token
            tok-len @ 0 == if
                "with without in" fail
            end
            "in" tok= if
                break
            end
            '_' name? not with-reserved? or if
                "[parser-with-invalid] invalid variable name in 'with'" fail
            end
            n @ for
                nlocals @ r@ - locals entry
                dup @ swap 8 + @ tok @ tok-len @ s= if
                    "a name twice in one with" fail-tok
                end
            end
            nlocals @ locals entry
            dup tok @ !
            dup 8 + tok-len @ !
            dup 16 + wdepth @ 1 + !
            24 + n @ !
            nlocals nlocals @ 1 + !
            n n @ 1 + !
        again
        n @ 0 == if
            "with without names" fail
        end
        wl @ wc @ with-end-check
        ct-tb-n @
        with s in
            "__with_enter_" tb-append n @ tb-dec 3 s @ tb-take str-text lg-op
        end
        n @ for 3 "__wl_0_0" lg-op 3 "swap" lg-op 3 "!" lg-op end
        "    sub r13, 8" say
        "    mov [r13], rbp" say
        "    mov rbp, r13" say
        "    sub r13, " type n @ 8 * put-dec nl
        n @ for
            pop-rax
            "    mov [rbp - " type r@ 8 * put-dec "], rax" say
        end
        wdepth wdepth @ 1 + !
        # (where the `with` is, for an error at it)
        wdepth @ 16 * wpos +
        with w in
            w @ wl @ ! w @ 8 + wc @ !
        end
        blk-type 4 !
        -1 2 0 block-body expect-end
        3 "__with_leave" lg-op
        1 unwind
        wdepth wdepth @ 1 - !
        nlocals nlocals @ n @ - !
    end
end

# A word defined with the name of a form (if, with, ...) is called where
# it is seen.
# -- flag: the token is a control word (no definition takes its name)
word control-word?
    "if" tok= "while" tok= or "for" tok= or "begin" tok= or "match" tok= or
    "break" tok= or "continue" tok= or "ret" tok= or
end

word compile-token
    tok @ c@ '"' == if 2 lg-op0 push-string ret end
    tok @ c@ '\'' == if char-value dup 1 swap 0 lg-op push-value ret end
    find-local dup -1 != if 3 "__wl_0_0" lg-op push-local ret end
    drop
    body-form? if ret end
    # (a control word is one whatever is defined of its name, as in l2c)
    control-word? not if
        find-word dup 0 != if dup lg-call call-entry ret end
        drop
    end
    "if" tok= if
        tok-line @ chain-line @ == if
            chain-line -1 !
            1 compile-if
            last-merged @ if
                chain-close 1 !
            end
        else
            0 compile-if
        end
        ret
    end
    "while" tok= if compile-while ret end
    "for" tok= if compile-for ret end
    "begin" tok= if compile-begin ret end
    "with" tok= if compile-with ret end
    "match" tok= if compile-match ret end
    "break" tok= if
        brk @ 0 >= if
            wdepth @ loop-depth @ - lg-leaves
            brk @ lg-fo @ == if 15 lg-op0 lg-fb 1 ! end
            5 brk @ lg-lab
        end
        1 asm-frame-exit not if brk @ loop-jump end
        ret
    end
    "continue" tok= if
        brk @ 0 >= if
            wdepth @ loop-depth @ - lg-leaves
            brk @ lg-fo @ == if lg-fc 1 ! end
            5 cont @ lg-lab
        end
        0 asm-frame-exit not if cont @ loop-jump end
        ret
    end
    "ret" tok= if
        wdepth @ lg-leaves
        9 lg-op0
        wdepth @ unwind
        checks-ret
        "    ret" say
        ret
    end
    "label" tok= if
        token 6 tok @ tok-len @ lg-op 0 lab-note
        put-user-label ":" say
        ret
    end
    "goto" tok= if
        token 5 tok @ tok-len @ lg-op 1 lab-note
        "    jmp " type put-user-label nl
        ret
    end
    "here" tok= if 2 lg-op0 put-here ret end
    "[" tok= if 13 lg-op0 put-list-begin ret end
    "]" tok= if 14 lg-op0 put-list-end ret end
    "{" tok= if 16 lg-op0 compile-bss-list ret end
    "CT" tok= if 3 tok @ tok-len @ lg-op 0 push-value ret end
    "compile-time" tok= if
        1 compile-time-now
        dup 32 + @ 6 != if
            call-entry
        else
            drop
        end
        ret
    end
    parse-number if dup 1 swap 0 lg-op push-value ret end
    drop
    leading-zero? if
        ct-tb-n @
        with s in
            "[parser-literal-invalid] integer literal '" tb-append tok @ tok-len @ tb-append
            "' has a leading zero; write it without the zeros, or use 0o for octal" tb-append
            s @ tb-take str-text fail-tok
        end
    end
    parse-float if 16 lg-op0 push-value ret end
    drop
    tok @ c@ '&' == tok-len @ 1 > and if 12 tok @ 1 + tok-len @ 1 - lg-op word-pointer ret end
    defining @ 0 != if
        defining @ dup @ swap 8 + @ tok @ tok-len @ s= if
            3 tok @ tok-len @ lg-op irec-add ret
        end
    end
    # (a compile-time built-in makes the word compile-only, as a
    # compile-only word does)
    in-rword @ if
        tok @ tok-len @ ct-builtin-id 0 != if
            3 tok @ tok-len @ lg-op
            ct-taint @ not if
                taint-name tok @ ! taint-len tok-len @ !
                taint-file file @ ! taint-line tok-line @ ! taint-col tok-column !
            end
            ct-taint 1 !
            ret
        end
    end
    3 tok @ tok-len @ lg-op
    add-ref
    "    call " type tok @ tok-len @ put-name nl
end

# addr n --: the token (else, do, again, =>) continues a block of that
# kind, opened outside a list literal still open: an error
word in-list-check
    lst-n @ if
        lst-n @ 1 - 8 * lsts + @ ctl-n @ == if
            ct-tb-n @
            with a n s in
                "[parser-control-mismatch] '" tb-append tok @ tok-len @ tb-append "' needs an open '" tb-append
                a @ n @ tb-append "', but the innermost open block is '['" tb-append
                s @ tb-take str-text fail-tok
            end
        end
    end
    drop drop
end

# --: a priority not followed by a definition (the token) is an error
word prio-check
    prio-set @ tok-len @ 0 > and if
        "word" tok= ":asm" tok= or ":py" tok= or "extern" tok= or "inline" tok= or "preserve" tok= or
        "priority" tok= or "macro" tok= or "const" tok= or not if
            prio-set 0 !
            ct-tb-n @
            with s in
                "[parser-priority-invalid] priority " tb-append prio @ tb-dec
                " must be followed by definition/extern" tb-append
                s @ tb-take str-text fail
            end
        end
    end
end

# -- flag: the innermost block open is a match's
word in-match-block?
    ctl-n @ ctl-base @ > if
        ctl-n @ 1 - 48 * ctl-fr + 8 + @ 5 ==
    else
        0
    end
end

word compile-body
    begin
        token
        disp-set
        prio-check
        ":py" tok= if
            body-form? drop
        end
        tok-len @ 0 == if 4 ret end
        rewrite? if continue end
        control-override? if continue end
        "end" tok= if
            lst-n @ if
                lst-n @ 1 - 8 * lsts + @ ctl-n @ == if
                    "[parser-control-mismatch] 'end' inside an unclosed '[' list literal (missing ']')" fail
                end
            end
            end-rules
            ctl-top-frame if
                close-ctl-frame
                settle if 0 ret end
                continue
            end
            0 ret
        end
        "else" tok= if "if" in-list-check 1 ret end
        "do" tok= if "while" in-list-check 2 ret end
        "again" tok= if "begin" in-list-check 3 ret end
        # (a clause's `[pattern] =>` only in the match's own block, as l2c
        # reads it: in a block inside it, a list literal and a word)
        in-match-block? if
            "=>" tok= if "match" in-list-check 6 ret end
            "[" tok= if
                header-ahead? if 5 ret end
            end
        end
        compile-token
        chain-close @ if
            chain-close 0 !
            0 ret
        end
        settle if 0 ret end
    again
end

# line kind merged -- ending: a block's body.  An if on the line given (an
# else's) continues the else's chain, and the end of that if ends the block
# too.  The block is on the control stack while it is read: kind 0 a
# definition's body, 1 an if's or an else's, 2 another block closed by end,
# 3 a begin's; merged when it is an if continuing an else-chain.
word block-body
    chain-line @
    with line kind merged old in
        ctl-n @ 16 * ctl +
        dup kind @ !
        8 + merged @ !
        ctl-n @ 48 * ctl-fr +
        dup 0 !
        dup 8 + blk-type @ !
        dup 16 + line @ !
        dup 24 + open-line @ if open-line @ else tok-line @ end !
        dup 32 + wdepth @ !
        40 + open-col @ if open-col @ else tok-column end !
        open-line 0 ! open-col 0 !
        blk-type 0 !
        ctl-n ctl-n @ 1 + !
        chain-line line @ !
        compile-body
        ctl-top-frame if
            "a block compile-time code opened is not closed" fail-tok
        end
        chain-line old @ !
        ctl-n ctl-n @ 1 - !
        last-merged ctl-n @ 16 * ctl + 8 + @ !
    end
end

# i -- kind merged: the block i places from the innermost (0)
word ctl-get
    ctl-n @ 1 - swap - 16 * ctl + dup @ swap 8 + @
end

# -- n: the ends after this token that close blocks opened before it, as
# l2c counts them: up to a definition at the start of a line, blocks opened
# after it closed by their own (an if on an else's line continuing its
# chain)
word free-ends
    cur @ src-end @ lineno @ mdepth @ tok @ tok-len @ tok-line @ 0 0
    with c e l d t n tl free depth in
        marks -1 !
        begin
            token
            tok-len @ 0 == if
                break
            end
            tok @ file @ 40 + @ == if 1 else tok @ 1 - c@ '\n' == end if
                "word" tok= ":asm" tok= or ":py" tok= or "extern" tok= or "inline" tok= or if
                    break
                end
            end
            "end" tok= if
                depth @ 8 * marks + -1 !
                depth @ 0 > if
                    depth depth @ 1 - !
                else
                    free free @ 1 + !
                end
                continue
            end
            "if" tok= if
                depth @ 8 * marks + @ tok-line @ == if
                    depth @ 8 * marks + -1 !
                else
                    depth depth @ 1 + !
                    depth @ 8 * marks + -1 !
                end
                continue
            end
            "else" tok= if
                depth @ 8 * marks + tok-line @ !
                continue
            end
            "match" tok= "word" tok= or "with" tok= or "for" tok= or "while" tok= or if
                depth depth @ 1 + !
                depth @ 8 * marks + -1 !
            end
        again
        cur c @ ! src-end e @ ! lineno l @ ! mdepth d @ !
        tok t @ ! tok-len n @ ! tok-line tl @ !
        free @
    end
end

# (at a definition's start) --: whether only its own end closes no block
# of it (then the rules below find as many ends as blocks open at each end),
# found when it is needed: where the body starts is kept
word check-regular
    regular -1 !
    def-cur cur @ ! def-end src-end @ ! def-line lineno @ ! def-depth mdepth @ !
end

word find-regular
    cur @ src-end @ lineno @ mdepth @
    with c e l d in
        cur def-cur @ ! src-end def-end @ ! lineno def-line @ ! mdepth def-depth @ !
        free-ends 1 == regular swap !
        cur c @ ! src-end e @ ! lineno l @ ! mdepth d @ !
    end
end

# l2c's rules for an end that closes an if or an else block: when more
# ends follow than the blocks open need, the ifs of the else-chain it closes
# are nested blocks instead, the innermost first, each closed by an end of
# its own; when fewer follow, it closes the if and else blocks open inside
# the one it is for too.
word end-rules
    ctl-n @ ctl-base @ - 1 <= if
        ret
    end
    0 ctl-get drop 1 != if
        ret
    end
    regular @ -1 == if
        find-regular
    end
    regular @ if
        ret
    end
    0 0 0 0 1 1
    with chain open total ifs inchain inifs in
        ctl-n @ ctl-base @ - for
            ctl-n @ ctl-base @ - r@ -
            ctl-get
            with kind merged in
                inchain @ if
                    merged @ if
                        chain chain @ 1 + !
                    else
                        inchain 0 !
                    end
                end
                merged @ not if
                    kind @ 0 != if
                        total total @ 1 + !
                    end
                    kind @ 1 == kind @ 2 == or if
                        open open @ 1 + !
                    end
                end
                inifs @ if
                    kind @ 1 == if
                        merged @ not if
                            ifs ifs @ 1 + !
                        end
                    else
                        inifs 0 !
                    end
                end
            end
        end
        free-ends
        with free in
            chain @ 0 > if
                free @ 1 - open @ 1 - -
                dup 0 > if
                    dup chain @ > if
                        drop chain @
                    end
                    with levels in
                        levels @ for
                            levels @ r@ - ctl-n @ 1 - swap - 16 * ctl + 8 + 0 !
                        end
                        open open @ levels @ + !
                        total total @ levels @ + !
                        ifs ifs @ levels @ + !
                    end
                else
                    drop
                end
            end
            total @ 1 > if
                open @ 1 - free @ 1 - 0 max -
                ifs @ min total @ 1 - min
                dup 0 > if
                    pending swap !
                else
                    drop
                end
            end
        end
    end
end

# ---- Lists -----------------------------------------------------------------
#
# [ ... ] runs the code between and captures the cells it leaves into a new
# mapping: their count, then the cells (l2c's code, with its capture
# stack).  { 1 2 3 } and { 1 2 }:5 store integer and character literals
# into a block of .bss of its own (the count, then the cells; :N cells,
# the missing ones 0).

word put-list-begin
    lst-n @ 8 * lsts + ctl-n @ !
    lst-n @ 16 * lstp + dup tok-line @ ! 8 + tok-column !
    lst-n lst-n @ 1 + !
    "    mov rax, [rel list_capture_sp]" say
    "    lea rdx, [rel list_capture_stack]" say
    "    mov [rdx + rax*8], r12" say
    "    inc rax" say
    "    mov [rel list_capture_sp], rax" say
end

word put-list-end
    lst-n @ 0 == if
        "[parser-control-underflow] ']' without a matching '['" fail-tok
    end
    lst-n @ 1 - 8 * lsts + @ ctl-n @ != if
        "[parser-control-mismatch] ']' needs an open '[', but a block opened in the list literal is still open" fail-tok
    end
    lst-n lst-n @ 1 - !
    new-label new-label
    with top done in
        "    mov rax, [rel list_capture_sp]" say
        "    dec rax" say
        "    mov [rel list_capture_sp], rax" say
        "    lea r11, [rel list_capture_stack]" say
        "    mov rbx, [r11 + rax*8]" say
        "    mov rcx, rbx" say
        "    sub rcx, r12" say
        "    shr rcx, 3" say
        "    mov [rel list_capture_tmp], rcx" say
        "    mov rsi, rcx" say
        "    inc rsi" say
        "    shl rsi, 3" say
        "    xor rdi, rdi" say
        "    mov rdx, 3" say
        "    mov r10, 34" say
        "    mov r8, -1" say
        "    xor r9, r9" say
        "    mov rax, 9" say
        "    syscall" say
        "    mov rdx, [rel list_capture_tmp]" say
        "    mov [rax], rdx" say
        "    xor rcx, rcx" say
        top @ def-label
        "    cmp rcx, rdx" say
        "    je " type done @ put-label nl
        "    mov r8, rdx" say
        "    dec r8" say
        "    sub r8, rcx" say
        "    shl r8, 3" say
        "    mov r9, [r12 + r8]" say
        "    mov [rax + 8 + rcx*8], r9" say
        "    inc rcx" say
        top @ jump
        done @ def-label
        "    mov r12, rbx" say
        push-rax
    end
end

word compile-bss-list
    nbss @ 0
    with k count in
        "    lea rax, [rel B" type k @ put-dec "]" say
        begin
            token
            tok-len @ 0 == if
                "unterminated { list" fail
            end
            "}" tok= if
                break
            end
            tok @ c@ '\'' == if
                char-value
            else
                parse-number not if
                    drop parse-float not if
                        ct-tb-n @
                        with s in
                            "[parser-bss-list-invalid] only int/char literals are allowed in '{}' lists; got '" tb-append
                            tok @ tok-len @ tb-append "'" tb-append
                            s @ tb-take str-text fail
                        end
                    end
                end
            end
            "    mov r11, " type put-hex nl
            "    mov qword [rax + " type count @ 1 + 8 * put-dec "], r11" say
            count count @ 1 + !
        again
        count @
        peek-token
        with pa pn in
            pn @ 1 > if pa @ c@ ':' == else 0 end if
                token
                tok tok @ 1 + ! tok-len tok-len @ 1 - !
                parse-number if
                    nip
                    dup count @ < if
                        "a { } list has more values than its size" fail-tok
                    end
                else
                    drop
                end
            end
        end
        with size in
            "    mov qword [rax], " type size @ put-dec nl
            size @ count @ - for
                "    mov qword [rax + " type size @ r@ - 1 + 8 * put-dec "], 0" say
            end
            nbss @ bss entry size @ !
            nbss nbss @ 1 + !
            push-rax
        end
    end
end

# ---- Match -----------------------------------------------------------------
#
# match [PATTERN] => BODY ... end, as l2c's in runtime code: the value on
# top is tested against each clause's pattern in turn, dropped, and the
# body of the first that fits runs.  A pattern: an integer, a character, a
# const, a string, a range (10..20), alternatives (1 | 2), * (any value) or
# _ (the default); with `when GUARD`, the clause fits only if the guard,
# run on a copy of the value, leaves a nonzero cell.  A string match takes
# two cells.

# -- flag: the [ read is a clause's header: [ ... ] followed by => or when
# (the input as it was)
word header-ahead?
    cur @ src-end @ lineno @ mdepth @ tok @ tok-len @ tok-line @
    with c e l d t n tl in
        0
        begin
            token
            tok-len @ 0 == if
                break
            end
            "\\" tok= if
                token
                continue
            end
            "]" tok= if
                token
                "=>" tok= "when" tok= or or
                break
            end
        again
        cur c @ ! src-end e @ ! lineno l @ ! mdepth d @ !
        tok t @ ! tok-len n @ ! tok-line tl @ !
    end
end

# -- value: of a pattern's integer, character or const
word pattern-value
    tok @ c@ '\'' == if
        char-value ret
    end
    parse-number if
        ret
    end
    drop
    find-word dup 0 != if
        dup 32 + @ 1 == if
            dup 40 + @ tok swap !
            48 + @ tok-len swap !
            pattern-value ret
        end
    end
    drop
    "invalid pattern" fail-tok
end

# value --
word put-cmp
    "    mov rbx, " type put-hex nl
    "    cmp rax, rbx" say
end

# hit --: the test of a number (or a range of them)
word number-test
    tok @ tok-len @ 0
    with a n at in
        n @ 2 > if
            n @ 2 - for
                at @ 0 == if
                    a @ n @ 1 - r@ - + dup c@ '.' == swap 1 + c@ '.' == and if
                        n @ 1 - r@ -
                        dup 0 > if at swap ! else drop end
                    end
                end
            end
        end
        at @ 0 > if
            tok-len at @ ! pattern-value
            tok a @ at @ + 2 + ! tok-len n @ at @ - 2 - ! pattern-value
            tok a @ ! tok-len n @ !
            new-label
            with hit lo hi out in
                lo @ hi @ > if
                    ct-tb-n @
                    with s in
                        "[match-pattern-invalid] empty range '" tb-append a @ n @ tb-append
                        "' (its start is past its end)" tb-append
                        s @ tb-take str-text fail-tok
                    end
                end
                "    mov rax, [r12]" say
                lo @ put-cmp
                "    jl " type out @ put-label nl
                hi @ put-cmp
                "    jle " type hit @ put-label nl
                out @ def-label
            end
        else
            "    mov rax, [r12]" say
            pattern-value put-cmp
            "    je " type put-label nl
        end
    end
end

# hit --: the test of a string
word string-test
    new-label decode-string
    with hit out a n in
        "    mov rcx, [r12]" say
        "    cmp rcx, " type n @ put-dec nl
        "    jne " type out @ put-label nl
        "    mov rsi, [r12 + 8]" say
        "    lea rdi, [rel S" type a @ n @ string-index put-dec "]" say
        "    repe cmpsb" say
        "    je " type hit @ put-label nl
        out @ def-label
    end
end

word compile-match
    new-label 0
    lg-on @ lg-mute @ 0 == and if lg-mtn @ 24 * lg-mt + else 0 end
    with done cells mrec in
        mrec @ if
            mrec @ 0 ! mrec @ 8 + 0 ! mrec @ 16 + 0 ! lg-mtn lg-mtn @ 3 + !
        end
        10 mrec @ lg-lab
        token
        "end" tok= if
            "    add r12, 8" say
            ret
        end
        "[" tok= not if
            # (the match block is open, as l2c's frame)
            ctl-n @ 16 * ctl + 2 !
            ctl-n @ 48 * ctl-fr +
            dup 8 + 5 ! dup 24 + dsp-line @ ! 40 + dsp @ col-of !
            ctl-n ctl-n @ 1 + !
            ct-tb-n @
            with s in
                "[match-pattern-invalid] 'match' must be followed by a '[pattern] =>' clause at " tb-append
                tb-dsp-at s @ tb-take str-text fail
            end
        end
        begin
            new-label new-label
            with hit next in
                begin
                    token
                    tok-len @ 0 == if
                        "unterminated pattern" fail
                    end
                    "]" tok= if
                        break
                    end
                    "|" tok= if
                        continue
                    end
                    "_" tok= "*" tok= or if
                        hit @ jump
                        continue
                    end
                    tok @ c@ '"' == if
                        cells @ 1 == if
                            "a match tests numbers or strings, not both" fail-tok
                        end
                        cells 2 !
                        hit @ string-test
                    else
                        cells @ 2 == if
                            "a match tests numbers or strings, not both" fail-tok
                        end
                        cells 1 !
                        hit @ number-test
                    end
                again
                cells @ 0 == if
                    cells 1 !
                end
                next @ jump
                hit @ def-label
                token
                "when" tok= if
                    cells @ 2 == if
                        "    mov rax, [r12 + 8]" say
                        push-rax
                        "    mov rax, [r12 + 8]" say
                    else
                        "    mov rax, [r12]" say
                    end
                    push-rax
                    blk-type 5 !
                    # (a guard's code is not in the definition's ops: as
                    # l2c keeps it, its own, the match's)
                    mrec @ if
                        mrec @ lg-guard
                    else
                        lg-mute lg-mute @ 1 + !
                        -1 2 0 block-body 6 expect
                        lg-mute lg-mute @ 1 - !
                    end
                    next @ branch
                else
                    "=>" tok= not if
                        "expected => or when" fail-tok
                    end
                end
                6 hit @ lg-lab
                "    add r12, " type cells @ 8 * put-dec nl
                blk-type 5 !
                -1 2 0 block-body
                11 lg-op0 5 done @ lg-lab
                done @ jump
                next @ def-label
                dup 0 == if
                    drop break
                end
                5 expect
            end
        again
        mrec @ if mrec @ cells @ ! end
        6 done @ lg-lab
        "    add r12, " type cells @ 8 * put-dec nl
        done @ def-label
    end
end

# ---- Macros ----------------------------------------------------------------
#
# A macro whose body is a quotation it emits: a call reads one token or
# quotation for each parameter, and the quotation's text, $NAME standing
# for the argument of that parameter, is read next.  The other macros'
# bodies are compile-time code: they are skipped, and a use of one is an
# error.

# value --
word pool-cell
    pool-free @ swap !
    pool-free pool-free @ 8 + !
end

# entry params count --: the token as a parameter of the macro: a name
# (not starting with a digit or holding brackets, quotes or $), not a
# reserved word, and not given before
word macro-param-check
    ct-tb-n @
    with e params count s in
        tok @ c@
        with c in
            c @ alpha? c @ '_' == or c @ 128 >= or not
        end
        tok @ tok-len @ "(){};,[]\"'`$" any-of? or if
            "[macro-signature-invalid] invalid macro parameter name '" tb-append tok @ tok-len @ tb-append
            "' in macro '" tb-append e @ @ e @ 8 + @ tb-append "'" tb-append
            s @ tb-take str-text fail-tok
        end
        "if" tok= "else" tok= or "for" tok= or "while" tok= or "do" tok= or "word" tok= or "with" tok= or
        "begin" tok= or "end" tok= or "again" tok= or "continue" tok= or "break" tok= or "exit" tok= or
        "get_addr" tok= or if
            "[macro-signature-invalid] '" tb-append tok @ tok-len @ tb-append
            "' is a reserved word and cannot be a parameter of macro '" tb-append e @ @ e @ 8 + @ tb-append
            "'" tb-append
            s @ tb-take str-text fail-tok
        end
        count @ for
            params @ 8 + r@ 1 - 16 * + dup @ swap 8 + @ tok @ tok-len @ s= if
                "[macro-signature-invalid] duplicate macro parameter '" tb-append tok @ tok-len @ tb-append
                "' in macro '" tb-append e @ @ e @ 8 + @ tb-append "'" tb-append
                s @ tb-take str-text fail-tok
            end
        end
    end
end

# addr n set-addr set-n -- flag: a byte of the text is in the set
word any-of?
    with a n sa sn in
        n @ for
            sa @ sn @ a @ n @ + r@ - c@ byte-in? if
                1 ret
            end
        end
        0
    end
end

# set-addr set-n byte -- flag
word byte-in?
    with sa sn b in
        sn @ for
            sa @ sn @ + r@ - c@ b @ == if
                1 ret
            end
        end
        0
    end
end

word compile-macro
    token
    tok-len @ 0 == if
        "macro without a name" fail
    end
    add-word
    pool-free @ 0
    with e params count in
        0 pool-cell
        token
        "(" tok= if
            begin
                token
                tok-len @ 0 == if
                    "unterminated parameters" fail
                end
                ")" tok= if
                    break
                end
                e @ params @ count @ macro-param-check
                tok @ pool-cell tok-len @ pool-cell
                count count @ 1 + !
            again
            token
        end
        params @ count @ !
        e @ params @ macro-body
        e @ 104 + @ dup if 64 + cur @ ! else drop end
        e @ publish
        e @ 32 + @ 6 == if
            e @ 104 + @ ct-eager
        end
    end
end

# entry params --: a macro's body, from the token read on: a quotation
# that it emits, or code (up to its ;)
word macro-body
    with e params in
        e @ 56 + params @ !
        e @ 32 + 6 !
        e @ tok @ tok-line @ ct-record-at
        e @ 104 + @
        dup 40 + params @ !
        48 + 7 !
        e @ 112 + 2 !
        tok @ c@ '`' == tok @ tok-len @ has-splice? not and if
            e @ 40 + tok @ 1 + !
            e @ 48 + tok-len @ 2 - !
            token
            "emit" tok= if
                token
                ";" tok= if
                    e @ 32 + 5 !
                    ret
                end
            end
        end
        # (read as l2c reads it, a definition of the macro's name: its ; at
        # the level of its blocks)
        cur-def e @ ! cur-mac e @ @ ! cur-mac-n e @ 8 + @ !
        0 0 0 -1
        with depth eline lists guard in
            begin
                disp-set
                tok-len @ 0 == if
                    ct-tb-n @
                    with s in
                        "[parser-macro-unterminated] unterminated macro definition '" tb-append e @ @ e @ 8 + @ tb-append
                        "' (missing ';')" tb-append
                        s @ tb-take str-text ltok-at dg-error 2drop
                    end
                    "unclosed definition at EOF" ltok-at dg-error 2drop
                    dg-finish
                end
                ";" tok= depth @ 0 == and if
                    break
                end
                "[" tok= if
                    lists lists @ 1 + !
                end
                "]" tok= lists @ 0 > and if
                    lists lists @ 1 - !
                end
                "end" tok= lists @ 0 == and if
                    depth @ 0 == if
                        ct-tb-n @
                        with s in
                            "[parser-unexpected-end] unexpected 'end' at " tb-append tb-tok-at
                            s @ tb-take str-text fail
                        end
                    end
                    # (a match guard's `when` with no `=>` before it)
                    guard @ 0 >= if
                        guard @ mb-note
                        "[match-pattern-invalid] a match guard ('when') has no '=>'" fail
                    end
                    depth depth @ 1 - !
                end
                "word" tok= lists @ 0 == and if
                    depth @ mb-note
                    nested-def-error
                end
                "do" tok= lists @ 0 == and depth @ 0 > and if
                    depth @ 24 * mb-blocks + 16 + 2 !
                end
                "when" tok= lists @ 0 == and if
                    guard depth @ !
                end
                "=>" tok= depth @ guard @ == and if
                    guard -1 !
                end
                "again" tok= depth @ 0 > and lists @ 0 == and if
                    depth depth @ 1 - !
                end
                "else" tok= if
                    eline tok-line @ !
                end
                "if" tok= tok-line @ eline @ == and not lists @ 0 == and
                "if" tok= "while" tok= or "for" tok= or "begin" tok= or "with" tok= or "match" tok= or and if
                    depth depth @ 1 + !
                    depth @ 24 * mb-blocks +
                    with b in
                        b @ tok-line @ ! b @ 8 + tok-column !
                        b @ 16 +
                        "while" tok= if 1 else "if" tok= if 3 else "for" tok= if 4 else
                        "begin" tok= if 5 else "with" tok= if 6 else 7 end end end end end !
                    end
                end
                "\\" tok= if
                    token
                end
                token
            again
        end
        cur-def 0 ! cur-mac-n 0 !
    end
end

# The blocks open in a macro's body as it is read, by depth (from 1): line,
# column, kind (1 while_open, 2 while, 3 if, 4 for, 5 begin, 6 with, 7
# match)
inline word mb-blocks wpos 0x7000 + end

# depth --: the next error's block note: the innermost of those blocks but
# a `with`
word mb-note
    with d in
        while d @ 0 > if d @ 24 * mb-blocks + 16 + @ 6 == else 0 end do
            d d @ 1 - !
        end
        d @ 0 > if
            d @ 24 * mb-blocks +
            ct-tb-n @
            with b s in
                "inside '" tb-append
                b @ 16 + @ match
                    [1] => "while_open" [2] => "while" [3] => "if" [4] => "for" [5] => "begin"
                    [_] => "match"
                end
                tb-append "' block opened at " tb-append b @ @ tb-dec ":" tb-append b @ 8 + @ tb-dec
                s @ tb-take str-text dg-fn swap ! dg-fa swap !
            end
        end
    end
end

# msg-addr msg-len -- msg-addr msg-len 0 0 file line: an error at the token
# before the token (the last one read, at the end of the input), without
# the parser's notes
word ltok-at
    dg-col ltok @ col-of ! dg-len ltok-len @ ! dg-line ltok-line @ ! dg-noctx 1 !
    0 0 ltok-file @ ltok-line @
end

# addr n -- flag: the quotation has a $( ) (then its macro is code)
word has-splice?
    with a n in
        while n @ 1 > do
            a @ c@ '\\' == if
                a a @ 1 + ! n n @ 1 - !
            else
                a @ c@ '$' == a @ 1 + c@ '(' == and if
                    1 ret
                end
            end
            a a @ 1 + ! n n @ 1 - !
        end
        0
    end
end

# c -- flag: a byte of a parameter's name
word name-byte?
    with c in
        c @ alnum? c @ '_' == or c @ 0x7f > or
    end
end

# addr n params args --: the argument of the parameter named
word put-argument
    with a n params args in
        params @ @ for
            params @ @ r@ -
            with i in
                params @ 8 + i @ 16 * + dup @ swap 8 + @ a @ n @ s= if
                    args @ i @ 16 * + dup @ swap 8 + @ pool-append
                    ret
                end
            end
        end
        "unknown macro parameter" a @ n @ file @ tok-line @ fail-at
    end
end

# entry --
word expand-macro
    with e in
        e @ 56 + @ pool-free @
        with params args in
            params @ @ for
                token
                tok-len @ 0 == if
                    "missing macro argument" fail
                end
                tok @ c@ '`' == if
                    tok @ 1 + pool-cell tok-len @ 2 - pool-cell
                else
                    tok @ pool-cell tok-len @ pool-cell
                end
            end
            e @ 40 + @ e @ 48 + @ pool-free @
            with p n start in
                while n @ 0 > do
                    p @ c@
                    with c in
                        c @ '\\' == n @ 1 > and if
                            p @ 1 + c@
                            dup '`' == over '$' == or swap '\\' == or if
                                p p @ 1 + ! n n @ 1 - !
                            end
                            p @ c@ pool-byte
                            p p @ 1 + ! n n @ 1 - !
                        else
                            c @ '$' == if
                                p p @ 1 + ! n n @ 1 - !
                                p @ 0
                                with s len in
                                    while n @ 0 > if p @ c@ name-byte? else 0 end do
                                        p p @ 1 + ! n n @ 1 - ! len len @ 1 + !
                                    end
                                    len @ 0 == if
                                        "$( ) in a macro is not taken" fail-tok
                                    end
                                    s @ len @ params @ args @ put-argument
                                end
                            else
                                c @ pool-byte
                                p p @ 1 + ! n n @ 1 - !
                            end
                        end
                    end
                end
                start @ pool-free @ push-input
            end
        end
    end
end

# ---- C functions -----------------------------------------------------------
#
# extern NAME IN OUT (IN integers, a result when OUT is not 0), extern NAME
# (the call alone), and extern RET NAME(TYPE name, ...), as l2c: the
# arguments are taken from the stack, the first deepest, into rdi ... r9
# and xmm0 ... xmm7 (a double is a cell of its bits, a float that double
# narrowed), the rest on the native stack; an int, short or char result is
# extended by its type, a float one widened to a double.  A variadic one
# takes the count of its extra arguments, a literal, last.  Structs by value
# are not taken.  The program is then linked with libc:
#
#     ld prog.o -o prog -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm
#
# An extern's signature, in the pool: its result's type, the number of its
# parameters, whether it is variadic, whether it is a bare call, and the
# type of each parameter.  The types: 0 void, 1 a 64-bit integer or a
# pointer, 2 double, 3 float, 11 int, 12 unsigned int, 13 short, 14
# unsigned short, 15 char, 16 unsigned char or bool.

# addr n -- type: of a C type's name, its words joined by spaces
word type-code
    with a n in
        a @ n @ "void" s= if 0 ret end
        a @ n @ "double" s= a @ n @ "f64" s= or if 2 ret end
        a @ n @ "float" s= a @ n @ "f32" s= or if 3 ret end
        a @ n @ "int" s= a @ n @ "int32_t" s= or a @ n @ "i32" s= or if 11 ret end
        a @ n @ "unsigned int" s= a @ n @ "uint32_t" s= or a @ n @ "u32" s= or if 12 ret end
        a @ n @ "short" s= a @ n @ "short int" s= or a @ n @ "int16_t" s= or a @ n @ "i16" s= or if 13 ret end
        a @ n @ "unsigned short" s= a @ n @ "unsigned short int" s= or
        a @ n @ "uint16_t" s= or a @ n @ "u16" s= or if 14 ret end
        a @ n @ "char" s= a @ n @ "signed char" s= or a @ n @ "int8_t" s= or a @ n @ "i8" s= or if 15 ret end
        a @ n @ "unsigned char" s= a @ n @ "uint8_t" s= or a @ n @ "u8" s= or
        a @ n @ "bool" s= or a @ n @ "_Bool" s= or if 16 ret end
        # (struct NAME, or another name, maybe a cstruct's: found when the
        # function is called, as l2c finds it when it writes the call)
        n @ 7 >= if a @ 7 "struct " s= else 0 end
        with st in
            st @ if
                a a @ 7 + ! n n @ 7 - !
            end
            # (a record of the name: its length, whether struct, its bytes;
            # kept with the sources, as the pool is reused)
            src-free @ 7 + -8 band src-free swap !
            src-free @
            dup n @ !
            dup 8 + st @ !
            src-free over 16 + !
            a @ n @ src-append
            0 swap -
        end
    end
end

# addr n -- flag: a qualifier, left out of a type
word qualifier?
    with a n in
        a @ n @ "const" s= a @ n @ "volatile" s= or
        a @ n @ "restrict" s= or a @ n @ "register" s= or
    end
end

# parts n stars default -- type: the type the n tokens of parts (an array
# of address and length pairs) spell, with the stars after them; with no
# words, the default (-1: an error)
word c-type
    pool-free @
    with parts n stars default start in
        n @ for
            parts @ n @ r@ - 16 * + dup @ swap 8 + @
            pool-free @
            with a k mark in
                pool-free @ start @ > if
                    ' ' pool-byte
                end
                pool-free @
                k @ for
                    a @ k @ + r@ - c@
                    dup '*' == if
                        drop stars stars @ 1 + !
                    else
                        pool-byte
                    end
                end
                pool-free @ over -
                with w wn in
                    wn @ 0 == w @ wn @ qualifier? or if
                        pool-free mark @ !
                    end
                end
            end
        end
        start @ pool-free @ start @ -
        pool-free start @ !
        with a n in
            n @ 0 == if
                default @ 0 < if
                    "expected a C type" fail-tok
                end
                default @
            else
                a @ n @ type-code
            end
        end
        stars @ 0 > if
            drop 1
        end
    end
end

# addr n -- flag: a token that can be part of a C function's type and name
# (letters, digits, _ and *; - and . after a letter)
word prefix-token?
    with a n in
        n @ 0 == if 0 ret end
        a @ n @ "word" s= a @ n @ "end" s= or a @ n @ ":asm" s= or a @ n @ "extern" s= or
        a @ n @ "import" s= or a @ n @ "priority" s= or a @ n @ "macro" s= or
        a @ n @ "inline" s= or a @ n @ "preserve" s= or if
            0 ret
        end
        0
        with ident in
            n @ for
                a @ n @ + r@ - c@
                with c in
                    c @ '*' != if
                        c @ alnum? c @ '_' == or if
                            ident @ not c @ digit-value 10 < and if
                                0 ret
                            end
                            ident 1 !
                        else
                            ident @ c @ '-' == c @ '.' == or and not if
                                0 ret
                            end
                        end
                    end
                end
            end
        end
        1
    end
end

# -- pairs n flag: the tokens up to a (, and whether there is one (else the
# input is as it was after the first)
word read-prefix
    pool-free @ 0 cur @ src-end @ lineno @ mdepth @ tok @ tok-len @ tok-line @
    with pre np c e l d t n tl in
        tok @ tok-len @ prefix-token? not if
            pre @ 0 0 ret
        end
        tok @ pool-cell tok-len @ pool-cell
        np 1 !
        begin
            peek-token
            with pa pn in
                pa @ pn @ "(" s= if
                    token
                    pre @ np @ 1 ret
                end
                pa @ pn @ prefix-token? not if
                    cur c @ ! src-end e @ ! lineno l @ ! mdepth d @ !
                    tok t @ ! tok-len n @ ! tok-line tl @ !
                    pre @ 0 0 ret
                end
                token
                tok @ pool-cell tok-len @ pool-cell
                np np @ 1 + !
            end
        again
    end
end

# type ... n variadic bare result --: the signature, for the entry
word put-signature
    pool-free @
    with n variadic bare result sig in
        result @ pool-cell n @ pool-cell variadic @ pool-cell bare @ pool-cell
        n @ for
            xargs n @ r@ - 8 * + @ pool-cell
        end
        sig @
    end
end

# The parameters, after the (: their types in xargs; -- n variadic
word read-params
    0 0
    with n variadic in
        peek-token ")" s= if
            token
            0 0 ret
        end
        begin
            pool-free @ 0 0
            with parts count closing in
                begin
                    token
                    tok-len @ 0 == if
                        "unterminated extern signature" fail
                    end
                    "," tok= ")" tok= or if
                        ")" tok= closing swap !
                        break
                    end
                    tok @ pool-cell tok-len @ pool-cell
                    count count @ 1 + !
                again
                count @ 1 == if
                    parts @ @ parts @ 8 + @ "..." s= if
                        closing @ not if
                            "expected ) after ..." fail-tok
                        end
                        n @ 1 ret
                    end
                end
                count @ 0 == if
                    "missing parameter type" fail-tok
                end
                count @ 1 == n @ 0 == and closing @ and if
                    parts @ @ parts @ 8 + @ "void" s= if
                        0 0 ret
                    end
                end
                count @ 0
                with types stars in
                    count @ 1 > if
                        parts @ count @ 1 - 16 * + dup @ swap 8 + @
                        with a k in
                            while k @ 0 > if a @ c@ '*' == else 0 end do
                                a a @ 1 + ! k k @ 1 - ! stars stars @ 1 + !
                            end
                            0
                            k @ for
                                a @ k @ + r@ - c@ '*' == or
                            end
                            k @ 0 > swap not and if
                                types count @ 1 - !
                            else
                                stars 0 !
                            end
                        end
                    end
                    n @ 64 >= if
                        "too many parameters" fail
                    end
                    xargs n @ 8 * + parts @ types @ stars @ -1 c-type !
                    n n @ 1 + !
                end
                pool-free parts @ !
                closing @ if
                    n @ 0 ret
                end
            end
        again
    end
end

word compile-extern
    prio-set @ not if
        prio 1 !
    end
    token
    tok-len @ 0 == if
        "extern without a name" fail
    end
    peek-token
    with pa pn in
        pn @ 0 > if pa @ c@ digit-value 10 < else 0 end
    end
    if
        # NAME IN OUT
        add-word
        token parse-number drop
        0
        peek-token drop c@ digit-value 10 < if
            drop token parse-number drop
        end
        with e ni no in
            ni @ for
                xargs ni @ r@ - 8 * + 1 !
            end
            e @ ni @ 0 0 no @ 0 != put-signature extern-entry
        end
        ret
    end
    read-prefix
    with pre np found in
        found @ not if
            add-word 0 0 1 0 put-signature extern-entry ret
        end
        pre @ np @ 1 - 16 * + dup @ swap 8 + @
        0
        with a k stars in
            while k @ 0 > if a @ c@ '*' == else 0 end do
                a a @ 1 + ! k k @ 1 - ! stars stars @ 1 + !
            end
            pre @ np @ 1 - stars @ 11 c-type
            read-params
            with result n variadic in
                tok a @ ! tok-len k @ !
                k @ 0 == if
                    "expected a function name" fail-tok
                end
                add-word n @ variadic @ 0 result @ put-signature extern-entry
            end
        end
    end
end

# callback RET NAME(TYPE name, ...): NAME.cb pushes the address of a C
# function of that signature which runs the word NAME on the program's
# stacks (those its C call recorded, else the registers' less 512 bytes:
# a signal handler's), as l2c's: the arguments pushed in C order (narrow
# integers extended by their types, a float widened), the top cell
# returned.

# type -- the instruction extending a narrow integer (0 0 when none)
word extension
    dup 11 == if drop "movsxd rax, eax" ret end
    dup 12 == if drop "mov eax, eax" ret end
    dup 13 == if drop "movsx rax, ax" ret end
    dup 14 == if drop "movzx eax, ax" ret end
    dup 15 == if drop "movsx rax, al" ret end
    16 == if "movzx eax, al" ret end
    0 0
end

# name-addr name-len --: the label of a callback's C entry
word put-cb-label "l2cb_" type put-name end

word compile-callback
    token
    read-prefix
    with pre np found in
        found @ not np @ 2 < or if
            "callback expects a C signature: TYPE NAME(...)" fail
        end
        pre @ np @ 1 - 16 * + dup @ swap 8 + @
        0
        with a k stars in
            while k @ 0 > if a @ c@ '*' == else 0 end do
                a a @ 1 + ! k k @ 1 - ! stars stars @ 1 + !
            end
            pre @ np @ 1 - stars @ -1 c-type c-resolve-type
            read-params
            with result n variadic in
                variadic @ if
                    "a callback cannot be variadic" fail
                end
                n @ for
                    xargs r@ 1 - 8 * + dup @ c-resolve-type !
                end
                result @ 100 >= if
                    "a callback does not take a struct by value" fail
                end
                n @ for
                    xargs r@ 1 - 8 * + @ 100 >= if
                        "a callback does not take a struct by value" fail
                    end
                end
                # (the label of the C entry is the word's own, l2cb_ before it)
                a @ k @
                with w wn in
                    pool-free @
                    a @ k @ pool-append ".cb" pool-str
                    tok swap ! tok-len k @ 3 + !
                    add-word
                    with e in
                        e @ put-def-label
                        "    lea rax, [rel " type w @ wn @ put-cb-label "]" say
                        "    sub r12, 8" say
                        "    mov [r12], rax" say
                        "    ret" say
                        w @ wn @ put-cb-label ":" say
                        "    push rbp" say
                        "    mov rbp, rsp" say
                        "    push rbx" say
                        "    push r12" say
                        "    push r13" say
                        "    push r14" say
                        "    push r15" say
                        "    push qword [rel l2_c_stacks]" say
                        "    push qword [rel l2_c_stacks + 8]" say
                        "    sub rsp, 8" say
                        "    mov rax, [rel l2_c_stacks]" say
                        "    test rax, rax" say
                        "    jz " type w @ wn @ put-cb-label "_stacks" say
                        "    mov r12, rax" say
                        "    mov r13, [rel l2_c_stacks + 8]" say
                        w @ wn @ put-cb-label "_stacks:" say
                        "    sub r12, 512" say
                        "    sub r13, 512" say
                        n @ 0 > if
                            "    sub r12, " type n @ 8 * put-dec nl
                        end
                        0 0 0
                        with gp xmm stacked in
                            n @ for
                                n @ r@ -
                                with i in
                                    xargs i @ 8 * + @
                                    with ty in
                                        ty @ 2 == ty @ 3 == or
                                        with fp in
                                            fp @ xmm @ 8 < and if
                                                ty @ 3 == if
                                                    "    cvtss2sd xmm" type xmm @ put-dec ", xmm" type xmm @ put-dec nl
                                                end
                                                "    movq rax, xmm" type xmm @ put-dec nl
                                                xmm xmm @ 1 + !
                                            else
                                                fp @ not gp @ 6 < and if
                                                    "    mov rax, " type gp @ put-int-reg nl
                                                    gp gp @ 1 + !
                                                else
                                                    "    mov rax, [rbp + " type stacked @ 8 * 16 + put-dec "]" say
                                                    stacked stacked @ 1 + !
                                                    ty @ 3 == if
                                                        "    movq xmm15, rax" say
                                                        "    cvtss2sd xmm15, xmm15" say
                                                        "    movq rax, xmm15" say
                                                    end
                                                end
                                                ty @ extension
                                                dup 0 > if
                                                    "    " type say
                                                else
                                                    drop drop
                                                end
                                            end
                                            "    mov [r12 + " type n @ 1 - i @ - 8 * put-dec "], rax" say
                                        end
                                    end
                                end
                            end
                        end
                        # (the word called as any call of it is)
                        tok w @ ! tok-len wn @ ! tok-line lineno @ !
                        add-ref
                        "    call " type w @ wn @ put-name nl
                        result @ 0 != if
                            "    mov rax, [r12]" say
                            result @ 2 == result @ 3 == or if
                                "    movq xmm0, rax" say
                            end
                            result @ 3 == if
                                "    cvtsd2ss xmm0, xmm0" say
                            end
                        end
                        "    add rsp, 8" say
                        "    pop qword [rel l2_c_stacks + 8]" say
                        "    pop qword [rel l2_c_stacks]" say
                        "    pop r15" say
                        "    pop r14" say
                        "    pop r13" say
                        "    pop r12" say
                        "    pop rbx" say
                        "    pop rbp" say
                        "    ret" say
                        e @ publish
                    end
                end
            end
        end
    end
end

# entry signature --: the entry an extern's
word extern-entry
    with e sig in
        e @ 32 + 7 !
        e @ 40 + sig @ !
        e @ @ e @ 8 + @ "l2_source_catalog_lookup" s= opt-se @ not and if
            # (l2c's runtime's: the program has no sources embedded, so
            # the lookup finds none: 0, and 0 at out_len)
            "l2_source_catalog_lookup:" say
            "    test rdx, rdx" say
            "    jz .none" say
            "    mov qword [rdx], 0" say
            ".none:" say
            "    xor eax, eax" say
            "    ret" say
        else
            "extern $" type e @ put-symbol nl
        end
        e @ 112 + dup @ 0x20000 bor !
        e @ publish
    end
end

# type -- type: a C type with its name found (see type-code)
word c-resolve-type
    dup 0 >= if ret end
    0 swap -
    with r in
        r @ 16 + r @ @ ctypes nctypes @ find-in
        dup -1 != if
            100 + ret
        end
        drop
        r @ 8 + @ if
            "unknown cstruct in a C signature" fail-tok
        end
        1
    end
end

# entry --: an extern's C name: its name after the last dot (an aliased
# extern's)
word put-symbol
    dup @ swap 8 + @
    with a n in
        n @
        while dup 0 > if dup 1 - a @ + c@ '.' != else 0 end do
            1 -
        end
        a @ over + n @ rot - type
    end
end

# n --
word put-int-reg
    dup 0 == if drop "rdi" type ret end
    dup 1 == if drop "rsi" type ret end
    dup 2 == if drop "rdx" type ret end
    dup 3 == if drop "rcx" type ret end
    4 == if "r8" type ret end
    "r9" type
end

# size --: memory of that size (an anonymous mmap) at r15
word put-mmap
    "    xor rdi, rdi" say
    "    mov rsi, " type put-dec nl
    "    mov rdx, 3" say
    "    mov r10, 34" say
    "    mov r8, -1" say
    "    xor r9, r9" say
    "    mov rax, 9" say
    "    syscall" say
    "    mov r15, rax" say
end

# k --: the k-th cell of the stack, [r12 + 8k]
word put-cell "[r12 + " type 8 * put-dec "]" type end

# entry --: a call of the extern
word put-extern-call
    dup 40 + @
    with e sig in
        sig @ 24 + @ if
            "    call $" type e @ put-symbol nl
            ret
        end
        sig @ 8 + @
        sig @ 16 + @ if
            on @ lit-end @ != if
                "a variadic C function takes the count of its extra arguments, a literal, last" fail-tok
            end
            on lit-at @ !
            pushed -1 !
            lit-val @ +
        end
        0 0 0 sig @ @ c-resolve-type
        with argc ints sses off result in
            # (a struct result in memory: its address first)
            result @ 100 >= if
                result @ ctype-entry 32 + @ 0 < if
                    ints 1 !
                end
            end
            # where each argument goes: xargs holds, for each, its
            # register's number or its offset, and whether it is in an xmm
            # register (1), a float in one (2), on the stack (3), a float
            # there (4), a struct in registers (5: the first integer and
            # xmm registers, the first in the low byte) or a struct on the
            # stack (6)
            argc @ 64 > if
                "too many arguments" fail-tok
            end
            argc @ for
                argc @ r@ -
                with i in
                    i @ sig @ 8 + @ < if
                        sig @ 32 + i @ 8 * + @ c-resolve-type
                    else
                        1
                    end
                    dup 2 == over 3 == or
                    with type sse in
                        type @ 100 >= if
                            type @ ctype-entry 0 0
                            with ce ni nx in
                                ce @ 32 + @ for
                                    ce @ 40 + ce @ 32 + @ r@ - 8 * + @ 2 == if
                                        nx nx @ 1 + !
                                    else
                                        ni ni @ 1 + !
                                    end
                                end
                                ce @ 32 + @ 0 >= ints @ ni @ + 6 <= and sses @ nx @ + 8 <= and if
                                    xargs i @ 16 * + ints @ sses @ 8 shl bor !
                                    xargs i @ 16 * + 8 + 5 !
                                    ints ints @ ni @ + !
                                    sses sses @ nx @ + !
                                else
                                    xargs i @ 16 * + off @ !
                                    xargs i @ 16 * + 8 + 6 !
                                    off off @ ce @ 16 + @ 7 + 8 / 8 * + !
                                end
                            end
                            continue
                        end
                        sse @ if sses @ 8 < else ints @ 6 < end if
                            sse @ if
                                sses @ type @ 3 == 2 1 rot if drop else nip end
                                sses sses @ 1 + !
                            else
                                ints @ 0
                                ints ints @ 1 + !
                            end
                        else
                            off @ type @ 3 == 4 3 rot if drop else nip end
                            off off @ 8 + !
                        end
                        with where how in
                            xargs i @ 16 * + where @ !
                            xargs i @ 16 * + 8 + how @ !
                        end
                    end
                end
            end
            "    mov r14, rsp" say
            "    sub rsp, " type off @ 15 + put-dec nl
            "    and rsp, -16" say
            result @ 100 >= if
                result @ ctype-entry 16 + @ 1 max put-mmap
                result @ ctype-entry 32 + @ 0 < if
                    "    mov rdi, r15" say
                end
            end
            argc @ for
                argc @ r@ -
                with idx in
                    xargs argc @ 1 - idx @ - 16 * + dup @ swap 8 + @
                    argc @ 1 - idx @ - dup sig @ 8 + @ < if 8 * sig @ 32 + + @ c-resolve-type else drop 1 end
                    with where how ty in
                        how @ 5 == if
                            "    mov rax, " type idx @ put-cell nl
                            where @ 0xff band where @ 8 shr ty @ ctype-entry
                            with gi xi ce in
                                ce @ 32 + @ for
                                    ce @ 32 + @ r@ -
                                    with k in
                                        ce @ 40 + k @ 8 * + @ 2 == if
                                            "    movq xmm" type xi @ put-dec
                                            xi xi @ 1 + !
                                        else
                                            "    mov " type gi @ put-int-reg
                                            gi gi @ 1 + !
                                        end
                                        ", [rax + " type k @ 8 * put-dec "]" say
                                    end
                                end
                            end
                        end
                        how @ 6 == if
                            "    mov rax, " type idx @ put-cell nl
                            ty @ ctype-entry 16 + @ 0
                            with size done in
                                while done @ 8 + size @ <= do
                                    "    mov r11, [rax + " type done @ put-dec "]" say
                                    "    mov qword [rsp + " type where @ put-dec " + " type done @ put-dec "], r11" say
                                    done done @ 8 + !
                                end
                                while done @ size @ < do
                                    "    mov r11b, byte [rax + " type done @ put-dec "]" say
                                    "    mov byte [rsp + " type where @ put-dec " + " type done @ put-dec "], r11b" say
                                    done done @ 1 + !
                                end
                            end
                        end
                        how @ 0 == if
                            "    mov " type where @ put-int-reg ", " type idx @ put-cell nl
                        end
                        how @ 1 == how @ 2 == or if
                            "    mov rax, " type idx @ put-cell nl
                            "    movq xmm" type where @ put-dec ", rax" say
                            how @ 2 == if
                                "    cvtsd2ss xmm" type where @ put-dec ", xmm" type where @ put-dec nl
                            end
                        end
                        how @ 3 == how @ 4 == or if
                            "    mov rax, " type idx @ put-cell nl
                            how @ 4 == if
                                "    movq xmm15, rax" say
                                "    cvtsd2ss xmm15, xmm15" say
                                "    movq rax, xmm15" say
                            end
                            "    mov qword [rsp + " type where @ put-dec "], rax" say
                        end
                    end
                end
            end
            argc @ 0 > if
                "    add r12, " type argc @ 8 * put-dec nl
            end
            "    mov al, " type sses @ put-dec nl
            # (the stacks, for a callback the function calls)
            "    mov [rel l2_c_stacks], r12" say
            "    mov [rel l2_c_stacks + 8], r13" say
            "    call $" type e @ put-symbol nl
            "    mov qword [rel l2_c_stacks], 0" say
            "    mov rsp, r14" say
            result @ 100 >= if
                result @ ctype-entry 0 0
                with ce ri rx in
                    ce @ 32 + @ for
                        ce @ 32 + @ r@ -
                        with k in
                            ce @ 40 + k @ 8 * + @ 2 == if
                                "    movq [r15 + " type k @ 8 * put-dec "], xmm" type rx @ put-dec nl
                                rx rx @ 1 + !
                            else
                                "    mov [r15 + " type k @ 8 * put-dec "], " type
                                ri @ if "rdx" else "rax" end type nl
                                ri ri @ 1 + !
                            end
                        end
                    end
                end
                "    sub r12, 8" say
                "    mov [r12], r15" say
                ret
            end
            begin
                result @ 0 == if ret end
                result @ 2 == result @ 3 == or if
                    result @ 3 == if
                        "    cvtss2sd xmm0, xmm0" say
                    end
                    "    movq rax, xmm0" say
                    push-rax
                    ret
                end
                result @ 11 == if "    movsxd rax, eax" say end
                result @ 12 == if "    mov eax, eax" say end
                result @ 13 == if "    movsx rax, ax" say end
                result @ 14 == if "    movzx eax, ax" say end
                result @ 15 == if "    movsx rax, al" say end
                result @ 16 == if "    movzx eax, al" say end
                push-rax
                break
            again
        end
    end
end

# A cstruct passed or returned by value (a type of 100 + its index): its
# eightbytes' classes, as l2c's (the SysV ABI's): ctypes' entry holds the
# count of eightbytes in registers (-1: in memory) at 32 and each one's
# class at 40 and 48: 0 none yet, 1 INTEGER, 2 SSE.

# cur in -- class: the two merged
word merge-class
    with cur inc in
        cur @ 0 == if inc @ ret end
        cur @ inc @ == if cur @ ret end
        cur @ 1 == inc @ 1 == or if 1 ret end
        inc @
    end
end

# entry chunk class --: merged into the entry's chunk (one past the second:
# in memory)
word add-class
    with e k c in
        k @ 1 > if
            e @ 32 + -1 !
            ret
        end
        e @ 40 + k @ 8 * +
        dup @ c @ merge-class !
    end
end

# type -- entry: a cstruct type's
word ctype-entry 100 - ctypes entry end

# type -- size
word c-size
    dup 100 >= if ctype-entry 16 + @ ret end
    dup 2 == over 1 == or if drop 8 ret end
    dup 3 == over 11 == or over 12 == or if drop 4 ret end
    dup 13 == swap 14 == or if 2 ret end
    1
end

# ---- Structs ---------------------------------------------------------------
#
# struct NAME (field F BYTES)* end, cstruct NAME (cfield F TYPE [COUNT])*
# end and cunion: as l2c, the words NAME.size, NAME.F.size, NAME.F.offset,
# NAME.F@ and NAME.F! (for a cstruct's 8-byte fields only) and a cstruct's
# NAME.align, written as inline words and read next.

# addr n --: into the pool
word pool-str pool-append end

# field-addr field-n suffix-addr suffix-n --: "inline word NAME.FIELDSUFFIX "
# (NAME the struct's, in the pool before the text, at sa sn)
word gen-head
    with fa fn xa xn in
        "inline word " pool-str
        struct-name @ struct-name-len @ pool-str
        fn @ 0 > if
            "." pool-str fa @ fn @ pool-str
        end
        xa @ xn @ pool-str " " pool-str
    end
end

# field-addr field-n suffix-addr suffix-n value --: a word of that value
word gen-value
    with v in
        gen-head v @ pool-dec " end\n" pool-str
    end
end

# field-addr field-n --: its @ and !
word gen-access
    with fa fn in
        fa @ fn @ "@" gen-head
        struct-name @ struct-name-len @ pool-str "." pool-str fa @ fn @ pool-str
        ".offset + @ end\n" pool-str
        fa @ fn @ "!" gen-head
        "swap " pool-str
        struct-name @ struct-name-len @ pool-str "." pool-str fa @ fn @ pool-str
        ".offset + swap ! end\n" pool-str
    end
end

word compile-struct
    token
    tok-len @ 0 == if
        "struct without a name" fail
    end
    struct-name tok @ ! struct-name-len tok-len @ !
    gen-place
    0 0
    with off nf in
        begin
            token
            tok-len @ 0 == if
                "unterminated struct" fail
            end
            "end" tok= if
                break
            end
            "field" tok= not if
                "expected field or end" fail-tok
            end
            token
            tok @ tok-len @
            token parse-number not if
                "invalid field size" fail-tok
            end
            with fa fn size in
                nf @ 24 * sfields +
                with r in
                    r @ fa @ ! r @ 8 + fn @ ! r @ 16 + size @ !
                end
                nf nf @ 1 + !
                off off @ size @ + !
            end
        again
        # (the struct's size first, then each field's words, as l2c's)
        pool-free @
        with start in
            "" ".size" off @ gen-value
            off 0 !
            nf @ for
                nf @ r@ - 24 * sfields +
                with r in
                    r @ @ r @ 8 + @ ".size" r @ 16 + @ gen-value
                    r @ @ r @ 8 + @ ".offset" off @ gen-value
                    r @ @ r @ 8 + @ gen-access
                    off off @ r @ 16 + @ + !
                end
            end
            gen-at 24 + start @ ! gen-at 32 + pool-free @ !
            start @ pool-free @ push-input
        end
    end
end

# --: the words of a struct are made at its name (the token, when it is in
# its file), as l2c's
word gen-place
    file @ if tok @ file @ 40 + @ >= tok @ file @ 32 + @ < and else 0 end if
        gen-at tok @ ! gen-at 8 + file @ ! gen-at 16 + tok-line @ !
    end
end

inline word cimp-q 0x20000b28 end
inline word rd-tok 0x20000b30 end       # the end of a compile-time word read ahead
inline word rd-len 0x20000b38 end       # (its address, length and line), where its
inline word rd-line 0x20000b40 end      # definition again is told
inline word et-a 0x20000b48 end         # ct-word-ahead?: the last end
inline word et-n 0x20000b50 end
inline word et-l 0x20000b58 end       # the header's name of the last cimport
inline word sfields 0x5d340000 end      # a struct's fields: name (address, length), size
inline word gen-at 0x5d348000 end       # where the words of text the compiler makes are
                                        # (a struct's name): address, file, line, and
                                        # the text (start, end)

# addr n -- size alignment: of a cfield's type (one token)
word cfield-size
    with a n in
        n @ 0 > if
            a @ n @ + 1 - c@ '*' == if
                8 8 ret
            end
        end
        a @ n @ "char" s= a @ n @ "int8_t" s= or a @ n @ "uint8_t" s= or a @ n @ "bool" s= or
        a @ n @ "_Bool" s= or a @ n @ "i8" s= or a @ n @ "u8" s= or if
            1 1 ret
        end
        a @ n @ "short" s= a @ n @ "int16_t" s= or a @ n @ "uint16_t" s= or
        a @ n @ "i16" s= or a @ n @ "u16" s= or if
            2 2 ret
        end
        a @ n @ "int" s= a @ n @ "int32_t" s= or a @ n @ "uint32_t" s= or
        a @ n @ "i32" s= or a @ n @ "u32" s= or a @ n @ "float" s= or a @ n @ "f32" s= or if
            4 4 ret
        end
        a @ n @ "void" s= if
            0 1 ret
        end
        8 8
    end
end

# union --: a cstruct (0) or a cunion (1)
word compile-cstruct
    token
    tok-len @ 0 == if
        "cstruct without a name" fail
    end
    struct-name tok @ ! struct-name-len tok-len @ !
    gen-place
    file @ if tok @ file @ 40 + @ >= tok @ file @ 32 + @ < and else 0 end not cimp-q @ 0 != and if
        gen-at cimp-q @ ! dup if gen-at cimp-q @ 1 - ! end
    end
    pool-free @ 0 1 0
    with union start off maxalign usize in
        nctypes @ ctypes entry
        dup 32 + 0 ! dup 40 + 0 ! 48 + 0 !
        begin
            token
            tok-len @ 0 == if
                "unterminated cstruct" fail
            end
            "end" tok= if
                break
            end
            "cfield" tok= not if
                "expected cfield or end" fail-tok
            end
            token
            tok @ tok-len @
            token
            # (its class: a nested cstruct's index, -1 INTEGER, -2 SSE)
            "struct" tok= if
                token
                tok @ tok-len @ ctypes nctypes @ find-in
                dup -1 == if
                    "unknown cstruct" fail-tok
                end
                dup ctypes entry dup 16 + @ swap 24 + @ rot
                peek-token
                with pa pn in
                    pn @ 0 > if pa @ c@ '*' == else 0 end if
                        token drop drop drop 8 8 -1
                    end
                end
            else
                tok @ tok-len @ cfield-size
                tok @ tok-len @ "float" s= tok @ tok-len @ "double" s= or
                tok @ tok-len @ "f32" s= or tok @ tok-len @ "f64" s= or
                tok-len @ 0 > if tok @ tok-len @ + 1 - c@ '*' != else 0 end and
                if -2 else -1 end
            end
            1
            peek-token
            with pa pn in
                pn @ 0 > if pa @ c@ digit-value 10 < else 0 end if
                    drop token parse-number drop
                    dup 0 <= if
                        "a cfield's count must be positive" fail-tok
                    end
                end
            end
            with fa fn size align cls count in
                size @ 0 <= if
                    "invalid cfield type" fail-tok
                end
                union @ if
                    off 0 !
                end
                align @ 1 > if
                    off off @ align @ + 1 - align @ / align @ * !
                end
                # (the classes of its elements' eightbytes)
                nctypes @ ctypes entry
                with ce in
                    count @ for
                        off @ count @ r@ - size @ * +
                        with at in
                            cls @ 0 >= if
                                cls @ ctypes entry
                                with ne in
                                    ne @ 32 + @ 0 < if
                                        ce @ 32 + -1 !
                                    else
                                        ne @ 32 + @ for
                                            ce @ at @ 8 / ne @ 32 + @ r@ - +
                                            ne @ 40 + ne @ 32 + @ r@ - 8 * + @ add-class
                                        end
                                    end
                                end
                            else
                                at @ 8 / at @ size @ + 1 - 8 /
                                with first last in
                                    cls @ -2 == first @ last @ != and if
                                        ce @ 32 + -1 !
                                    end
                                    last @ first @ - 1 + for
                                        ce @ last @ 1 + r@ - cls @ -2 == 2 1 rot if drop else nip end add-class
                                    end
                                end
                            end
                        end
                    end
                end
                size size @ count @ * !
                fa @ fn @ ".size" size @ gen-value
                fa @ fn @ ".offset" off @ gen-value
                size @ 8 == if
                    fa @ fn @ gen-access
                end
                off off @ size @ + !
                size @ usize @ > if
                    usize size @ !
                end
                align @ maxalign @ > if
                    maxalign align @ !
                end
            end
        again
        union @ if usize @ else off @ end
        maxalign @ 1 > if
            maxalign @ + 1 - maxalign @ / maxalign @ *
        end
        with total in
            nctypes @ ctypes entry
            dup struct-name @ !
            dup 8 + struct-name-len @ !
            dup 16 + total @ !
            dup 24 + maxalign @ !
            # (in memory past 16 bytes; else an eightbyte without a class
            # is INTEGER)
            total @ 16 > if
                dup 32 + -1 !
            end
            dup 32 + @ 0 == if
                dup 32 + total @ 7 + 8 / !
                dup 40 + @ 0 == if dup 40 + 1 ! end
                dup 48 + @ 0 == if dup 48 + 1 ! end
            end
            drop
            nctypes nctypes @ 1 + !
            # (its size and alignment read first, then its fields' words,
            # as l2c makes them)
            pool-free @
            with fend in
                "" ".size" total @ gen-value
                "" ".align" maxalign @ gen-value
                gen-at 24 + start @ ! gen-at 32 + pool-free @ !
                start @ fend @ push-input
                fend @ pool-free @ push-input
            end
        end
    end
end

# ---- Directives ------------------------------------------------------------
#
# As l2c, before a file is read: a line that starts with `ifdef NAME`,
# `ifndef NAME` (NAME the rest of the line), `elsedef`, `endif`, `define
# NAME` or `flags "OPTIONS"` is a directive, and the lines of a branch left
# out are dropped (here made blank, so the lines keep their numbers).

# p e kind -- p e kind flag: the line at p (to e) is the directive (kind
# 1 ifdef, 2 ifndef, 3 elsedef, 4 endif, 5 define, 6 flags) and its word,
# alone or followed by white space
word directive-is
    with p e kind w wn in
        p @ e @ kind @
        e @ p @ - wn @ >= if
            p @ wn @ w @ wn @ s= if
                e @ p @ - wn @ == if
                    1 ret
                end
                kind @ 3 < kind @ 5 >= or if
                    p @ wn @ + c@ 33 < ret
                end
            end
        end
        0
    end
end

# p e inactive -- kind arg-addr arg-len: the directive of the line at p
# (e its end, trimmed), kind 0 when it is none
word directive
    with p e inactive in
        p @ e @
        1 "ifdef" directive-is if 5 ret-arg ret end drop
        2 "ifndef" directive-is if 6 ret-arg ret end drop
        3 "elsedef" directive-is if drop drop drop 3 0 0 ret end drop
        4 "endif" directive-is if drop drop drop 4 0 0 ret end drop
        inactive @ not if
            5 "define" directive-is if 6 ret-arg ret end drop
            6 "flags" directive-is if 5 ret-arg flags-arg ret end drop
        end
        drop drop 0 0 0
    end
end

# p e kind n -- kind arg-addr arg-len: the argument after the directive's
# word (n bytes): the rest of the line, or for define its first word
word ret-arg
    with p e kind n in
        p @ n @ +
        while dup e @ < if dup c@ 33 < else 0 end do
            1 +
        end
        kind @ 5 == if
            dup
            while dup e @ < if dup c@ 32 > else 0 end do
                1 +
            end
        else
            e @
        end
        over -
        kind @ rot rot
    end
end

# kind addr n -- kind addr n: flags takes a string or an option (else the
# line is code, kind 0)
word flags-arg
    dup 0 > if
        over c@ dup '"' == swap '-' == or if
            ret
        end
    end
    drop drop drop 0 0 0
end

# addr n --: (a copy: a define's line is made blank)
word add-define
    c-string
    ndefs @ defs entry
    with a n e in
        e @ a @ !
        e @ 8 + n @ !
    end
    ndefs ndefs @ 1 + !
end

# addr n -- flag
word defined?
    defs ndefs @ find-in -1 !=
end

# start end --: blank, but the newlines
word blank
    with p e in
        while p @ e @ < do
            p @ c@ '\n' != if
                p @ 32 c!
            end
            p p @ 1 + !
        end
    end
end

# start end --
word preprocess
    0 0 1 lineno @
    with p e inactive ncond bol line in
        while p @ e @ < do
            p @ c@
            with c in
                c @ '\n' == if
                    p p @ 1 + ! bol 1 ! line line @ 1 + !
                    continue
                end
                c @ 33 < if
                    p p @ 1 + !
                    continue
                end
                # (the line's end, where it is needed)
                bol @ inactive @ or c @ '#' == or if
                    p @ e @ line-end
                else
                    p @
                end
                with q in
                    bol @ if
                        bol 0 !
                        p @ q @ trim inactive @ directive
                        with kind a n in
                            tok-line line @ !
                            kind @ 0 != if
                                kind @ 1 == kind @ 2 == or kind @ 5 == or kind @ 6 == or n @ 0 == and if
                                    "a directive without its name" fail
                                end
                                kind @ 5 == if
                                    a @ n @ add-define
                                end
                                kind @ 6 == if
                                    a @ c@ '-' == if
                                        a @ n @ flags-text
                                    end
                                end
                                kind @ 6 == if
                                    n @ 2 < if 0 else a @ c@ '"' == end if
                                        a @ 1 + n @ 1 -
                                        with fa fn in
                                            fa @ fn @ + fa @
                                            while over over > if dup c@ '"' != else 0 end do
                                                1 +
                                            end
                                            nip fa @ - fa @ swap flags-text
                                        end
                                    end
                                end
                                kind @ 1 == kind @ 2 == or if
                                    inactive @ not a @ n @ defined? kind @ 2 == if not end and
                                    ncond @ 8 * conds + over !
                                    ncond ncond @ 1 + !
                                    not if
                                        inactive inactive @ 1 + !
                                    end
                                end
                                kind @ 3 == kind @ 4 == or ncond @ 0 == and if
                                    "elsedef or endif without its ifdef" fail
                                end
                                kind @ 3 == if
                                    ncond @ 1 - 8 * conds +
                                    with top in
                                        inactive @ top @ @ if 0 else 1 end == if
                                            top @ @ if
                                                inactive inactive @ 1 + !
                                            else
                                                inactive inactive @ 1 - !
                                            end
                                            top @ top @ @ not !
                                        end
                                    end
                                end
                                kind @ 4 == if
                                    ncond ncond @ 1 - !
                                    ncond @ 8 * conds + @ not if
                                        inactive inactive @ 1 - !
                                    end
                                end
                                p @ q @ blank
                                p q @ !
                                continue
                            end
                        end
                    end
                    inactive @ if
                        p @ q @ blank
                        p q @ !
                        continue
                    end
                    c @ '#' == if
                        p q @ !
                        continue
                    end
                    c @ '"' == c @ '`' == or c @ '\'' == or if
                        p p @ 1 + !
                        while p @ e @ < if p @ c@ c @ != else 0 end do
                            p @ c@ '\\' == if
                                p p @ 1 + !
                            end
                            p @ e @ < if
                                p @ c@ '\n' == if
                                    line line @ 1 + !
                                end
                            end
                            p p @ 1 + !
                        end
                        p p @ 1 + !
                        continue
                    end
                    while p @ e @ < if p @ c@ 32 > else 0 end do
                        p p @ 1 + !
                    end
                end
            end
        end
        ncond @ 0 != if
            "an ifdef without its endif" fail
        end
    end
end

# ---- Import aliases --------------------------------------------------------
#
# import PATH as P: as l2c, the names the file defines (after word, :asm,
# macro, const, struct, cstruct, cunion, global, sized_global, and an
# extern's) become P.NAME in its text, and so do its references to them
# (&NAME too, and the words of its structs, NAME.FIELD...).  The text is
# read with l2c's rules for this: strings and character literals on one
# line, comments, and ( ) { } [ ] ; , each a token.

# c -- flag
word alias-sep?
    with c in
        c @ '(' == c @ ')' == or c @ '{' == or c @ '}' == or
        c @ ';' == or c @ ',' == or c @ '[' == or c @ ']' == or
    end
end

# p e -- start end name?: the next token from p (start = end = e when there
# is none)
word alias-next
    with p e in
        begin
            p @ e @ >= if
                e @ e @ 0 ret
            end
            p @ c@
            with c in
                c @ '#' == if
                    while p @ e @ < if p @ c@ '\n' != else 0 end do
                        p p @ 1 + !
                    end
                    continue
                end
                c @ 33 < if
                    p p @ 1 + !
                    continue
                end
                c @ alias-sep? if
                    p @ dup 1 + 0 ret
                end
                c @ '"' == c @ '\'' == or if
                    p @ 1 +
                    while dup e @ < if dup c@ c @ != over c@ '\n' != and else 0 end do
                        dup c@ '\\' == if 2 + else 1 + end
                    end
                    dup e @ < if 1 + end
                    e @ min
                    p @ swap 0 ret
                end
                p @
                while dup e @ < if
                    dup c@ dup 32 > over alias-sep? not and over '"' != and swap '\'' != and
                else
                    0
                end do
                    1 +
                end
                p @ swap 1 ret
            end
        again
    end
end

# addr n -- flag: a word that defines the name after it
word alias-definer?
    with a n in
        a @ n @ "word" s= a @ n @ ":asm" s= or a @ n @ ":py" s= or a @ n @ "macro" s= or
        a @ n @ "const" s= or a @ n @ "global" s= or a @ n @ "sized_global" s= or
        a @ n @ alias-struct? or
    end
end

word alias-struct?
    with a n in
        a @ n @ "struct" s= a @ n @ "cstruct" s= or a @ n @ "cunion" s= or
    end
end

# addr n struct? --
word add-aname
    nanames @ anames entry
    with a n st e in
        e @ a @ !
        e @ 8 + n @ !
        e @ 16 + st @ !
    end
    nanames nanames @ 1 + !
end

# start end --: the names the text defines
word alias-names
    nanames 0 !
    with p e in
        begin
            p @ e @ alias-next
            with s t nm in
                s @ e @ >= if
                    break
                end
                p t @ !
                nm @ if
                    s @ t @ over - alias-definer? if
                        p @ e @ alias-next
                        with s2 t2 nm2 in
                            nm2 @ if
                                s2 @ t2 @ over - s @ t @ over - alias-struct? add-aname
                            end
                        end
                    end
                    s @ t @ over - "extern" s= if
                        0 p @ 0
                        with found q prev in
                            # the token before a ( on the line
                            begin
                                q @ e @ alias-next
                                with s3 t3 nm3 in
                                    s3 @ e @ >= if break end
                                    s3 @ t @ > if
                                        t @ s3 @ over - 10 memchr? if break end
                                    end
                                    s3 @ t3 @ over - "(" s= if
                                        prev @ if
                                            found prev @ !
                                        end
                                        break
                                    end
                                    nm3 @ if s3 @ else 0 end prev swap !
                                    t t3 @ !
                                    q t3 @ !
                                end
                            again
                            found @ if
                                found @ dup e @ alias-next drop nip over - 0 add-aname
                            else
                                p @ e @ alias-next
                                if
                                    over - 0 add-aname
                                else
                                    drop drop
                                end
                            end
                        end
                    end
                end
            end
        again
    end
end

# addr n byte -- flag: the byte is in the bytes
word memchr?
    with a n b in
        0
        n @ for
            a @ n @ + r@ - c@ b @ == or
        end
    end
end

# addr n -- flag: one of the file's names, or a word of one of its structs
word alias-hit?
    with a n in
        nanames @ for
            nanames @ r@ - anames entry
            with e in
                e @ @ e @ 8 + @
                with ea en in
                    ea @ en @ a @ n @ s= if
                        1 ret
                    end
                    e @ 16 + @ n @ en @ 1 + > and if
                        a @ en @ ea @ en @ s= a @ en @ + c@ '.' == and if
                            1 ret
                        end
                    end
                end
            end
        end
        0
    end
end

# start end -- start' end': the text with the file's names as ALIAS.NAME,
# written after it
word alias-rename
    over over alias-names
    src-free @
    with p e out in
        p @
        with last in
            begin
                p @ e @ alias-next
                with s t nm in
                    s @ e @ >= if
                        break
                    end
                    p t @ !
                    nm @ if
                        s @ t @ over -
                        with a n in
                            a @ c@ '&' == n @ 1 > and
                            with amp in
                                amp @ if
                                    a a @ 1 + ! n n @ 1 - !
                                end
                                a @ n @ alias-hit? if
                                    last @ s @ over - src-append
                                    amp @ if
                                        "&" src-append
                                    end
                                    alias @ alias-len @ src-append
                                    "." src-append
                                    a @ n @ src-append
                                    last t @ !
                                end
                            end
                        end
                    end
                end
            again
            last @ e @ over - src-append
        end
        out @ src-free @
    end
end

# addr n --: at src-free
word src-append
    with a n in
        n @ for
            src-free @ a @ n @ + r@ - c@ c!
            src-free src-free @ 1 + !
        end
    end
end

# ---- C headers (cimport) ---------------------------------------------------
#
# cimport "header.h" [as P]: as l2c, the header through the C preprocessor
# (cc -E, run by sh), then read the way l2c reads it: its functions as
# C-form externs, its structs and unions as cstruct and cunion, the values
# of its enums and of its own integer #defines as consts; the externs and
# consts of priority -1.  The declarations are read in place of the line.
# Strings here are addresses and lengths in a scratch area; maps are
# tables of 32-byte entries (key, key length, value, value length), the
# newest first.

# c --
word cs-byte
    cs-free @ swap c!
    cs-free cs-free @ 1 + !
end

# addr n --
word cs-str
    with a n in
        n @ for
            a @ n @ + r@ - c@ cs-byte
        end
    end
end

# n --: signed, in decimal
word cs-dec
    dup 0 < if
        '-' cs-byte
        dup 1 63 shl == if
            drop "9223372036854775808" cs-str ret
        end
        0 swap -
    end
    dup 9 > if
        dup 10 / cs-dec
    end
    10 % '0' + cs-byte
end

# start -- addr n: the string from start to the scratch's end
word cs-done cs-free @ over - end

# c -- flag
word c-space?
    dup 32 == over 9 >= rot 13 <= and or
end

# c -- flag: a letter, digit or _ (ASCII)
word c-word?
    dup alnum? swap '_' == or
end

# c -- flag: a letter or _
word c-alpha?
    dup alnum? over digit? not and swap '_' == or
end

# addr n i -- byte: 0 past the end
word byte-at
    with a n i in
        i @ n @ < i @ 0 >= and if a @ i @ + c@ else 0 end
    end
end

# addr n i c -- pos: the first c at i or after (-1: none)
word find-byte
    with a n i c in
        while i @ n @ < do
            a @ i @ + c@ c @ == if
                i @ ret
            end
            i i @ 1 + !
        end
        -1
    end
end

# addr n i pa pn -- pos: the first pa at i or after (-1: none)
word find-str
    with a n i pa pn in
        while i @ pn @ + n @ <= do
            a @ i @ + pn @ pa @ pn @ s= if
                i @ ret
            end
            i i @ 1 + !
        end
        -1
    end
end

# addr n pa pn -- flag: addr starts with pa
word starts?
    with a n pa pn in
        n @ pn @ >= if a @ pn @ pa @ pn @ s= else 0 end
    end
end

# addr n -- addr' n': without white space around it
word c-trim
    with a n in
        while n @ 0 > if a @ c@ c-space? else 0 end do
            a a @ 1 + ! n n @ 1 - !
        end
        while n @ 0 > if a @ n @ + 1 - c@ c-space? else 0 end do
            n n @ 1 - !
        end
        a @ n @
    end
end

# addr n -- flag: a C identifier (ASCII)
word c-ident?
    with a n in
        n @ 0 == if 0 ret end
        a @ c@ c-alpha? not if 0 ret end
        n @ for
            a @ n @ + r@ - c@ c-word? not if 0 ret end
        end
        1
    end
end

# A map: a table of 32-byte entries and the address of its count.

# table count-addr ka kn va vn --: added (found before the older ones)
word map-set
    with tb cnt ka kn va vn in
        tb @ cnt @ @ 32 * +
        with e in
            e @ ka @ ! e @ 8 + kn @ ! e @ 16 + va @ ! e @ 24 + vn @ !
        end
        cnt @ cnt @ @ 1 + !
    end
end

# table count ka kn -- entry: the newest of that key (0: none)
word map-get
    with tb cnt ka kn in
        cnt @ @
        while dup 0 > do
            1 -
            tb @ over 32 * +
            with e in
                e @ @ e @ 8 + @ ka @ kn @ s= if
                    drop e @ ret
                end
            end
        end
        drop 0
    end
end

# The words of a string split at spaces (and tabs), in the table cwords:
# address and length each; -- count
word split-words
    0
    with a n cnt in
        0
        with i in
            while i @ n @ < do
                while i @ n @ < if a @ i @ + c@ dup 32 == swap 9 == or else 0 end do
                    i i @ 1 + !
                end
                i @ n @ < if
                    i @
                    while i @ n @ < if a @ i @ + c@ dup 32 != swap 9 != and else 0 end do
                        i i @ 1 + !
                    end
                    with s0 in
                        cwords cnt @ 16 * + a @ s0 @ + !
                        cwords cnt @ 16 * + 8 + i @ s0 @ - !
                        cnt cnt @ 1 + !
                    end
                end
            end
        end
        cnt @
    end
end

# k -- addr n: the k-th word split
word cword cwords swap 16 * + dup @ swap 8 + @ end

# addr n dirlines -- addr' n': comments taken out, the lines that start
# with # (with dirlines; else every # to the end of its line), lines
# joined at a \ before their end, white space as single spaces
word c-clean
    cs-free @ 1 0
    with a n dl start ls i in
        while i @ n @ < do
            a @ n @ i @ byte-at a @ n @ i @ 1 + byte-at
            with c c2 in
                c @ '/' == c2 @ '*' == and if
                    a @ n @ i @ 2 + "*/" find-str
                    dup 0 < if drop n @ else 2 + end i swap !
                    ' ' cs-byte
                    continue
                end
                c @ '/' == c2 @ '/' == and if
                    while i @ n @ < if a @ i @ + c@ '\n' != else 0 end do
                        i i @ 1 + !
                    end
                    continue
                end
                c @ '#' == dl @ not ls @ or and if
                    while i @ n @ < if a @ i @ + c@ '\n' != else 0 end do
                        i i @ 1 + !
                    end
                    continue
                end
                c @ '\\' == c2 @ '\n' == and if
                    ' ' cs-byte
                    i i @ 2 + !
                    continue
                end
                c @ '\n' == if
                    ls 1 !
                else
                    c @ c-space? not if
                        ls 0 !
                    end
                end
                c @ cs-byte
                i i @ 1 + !
            end
        end
        start @ cs-done
        cs-free @ 0
        with b bn out space in
            bn @ for
                b @ bn @ + r@ - c@
                with c in
                    c @ c-space? if
                        space 1 !
                    else
                        space @ cs-free @ out @ > and if
                            ' ' cs-byte
                        end
                        space 0 !
                        c @ cs-byte
                    end
                end
            end
            space @ if
                ' ' cs-byte
            end
            out @ cs-done
        end
    end
end

# addr n --: the typedefs of cleaned header text, in tdefs: `typedef TYPE
# NAME;` (words and stars), `typedef struct ... { ... } NAME;` (struct
# NAME) and `typedef R (*NAME)(...);` (void *)
word c-typedefs
    ntdefs 0 !
    with a n in
        a @ n @ 0 "typedef " find-str
        with t in
            while t @ 0 >= do
                a @ n @ t @ ';' find-byte
                t @ 8 +
                with semi body in
                    semi @ 0 < if
                        break
                    end
                    # (a struct's body holds ;s: the typedef ends after its })
                    a @ n @ body @ '{' find-byte
                    with brace in
                        brace @ 0 >= brace @ semi @ < and
                        a @ body @ + n @ body @ - "struct" starts? a @ body @ + n @ body @ - "union" starts? or and if
                            a @ n @ brace @ 1 + '}' find-byte
                            a @ n @ brace @ 1 + '{' find-byte
                            with close inner in
                                close @ 0 >= inner @ 0 < inner @ close @ > or and if
                                    a @ n @ close @ ';' find-byte
                                    dup 0 >= if semi swap ! else drop end
                                end
                            end
                        end
                    end
                    a @ body @ + semi @ body @ -
                    with d dl in
                        while dl @ 0 > if d @ dl @ + 1 - c@ ' ' == else 0 end do
                            dl dl @ 1 - !
                        end
                        d @ dl @ 0 '{' find-byte 0 >=
                        d @ dl @ 0 '(' find-byte 0 >=
                        with hb hp in
                            d @ dl @ "struct" starts? d @ dl @ "union" starts? or hb @ and if
                                d @ dl @ 0 '{' find-byte
                                with op in
                                    d @ dl @ op @ 1 + '}' find-byte
                                    with close in
                                        close @ 0 >= if
                                            d @ op @ + 1 + close @ op @ - 1 - 0 '{' find-byte 0 >=
                                            d @ dl @ close @ 1 + '{' find-byte 0 >= or not if
                                                close @ 1 +
                                                while d @ dl @ 2 pick byte-at ' ' == do 1 + end
                                                dup
                                                while d @ dl @ 2 pick byte-at c-word? do 1 + end
                                                with nm nmend in
                                                    nmend @
                                                    while d @ dl @ 2 pick byte-at ' ' == do 1 + end
                                                    dl @ ==
                                                    nmend @ nm @ > and
                                                    d @ dl @ nm @ byte-at c-alpha? and if
                                                        tdefs ntdefs d @ nm @ + nmend @ nm @ - map-get 0 == if
                                                            cs-free @
                                                            "struct " cs-str d @ nm @ + nmend @ nm @ - cs-str
                                                            cs-done
                                                            with va vn in
                                                                tdefs ntdefs d @ nm @ + nmend @ nm @ - va @ vn @ map-set
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            else hp @ hb @ not and if
                                # typedef R (*NAME)(params);
                                d @ dl @ 0 '(' find-byte 1 +
                                while d @ dl @ 2 pick byte-at ' ' == do 1 + end
                                d @ dl @ 2 pick byte-at '*' == if
                                    1 +
                                    while d @ dl @ 2 pick byte-at ' ' == do 1 + end
                                    dup
                                    while d @ dl @ 2 pick byte-at c-word? do 1 + end
                                    with q qe in
                                        qe @
                                        while d @ dl @ 2 pick byte-at ' ' == do 1 + end
                                        with r in
                                            qe @ q @ > d @ dl @ r @ byte-at ')' == and if
                                                r r @ 1 + !
                                                while d @ dl @ r @ byte-at ' ' == do r r @ 1 + ! end
                                                d @ dl @ r @ byte-at '(' == dl @ r @ > and
                                                d @ dl @ dl @ 1 - byte-at ')' == and if
                                                    tdefs ntdefs d @ q @ + qe @ q @ - map-get 0 == if
                                                        tdefs ntdefs d @ q @ + qe @ q @ - "void *" map-set
                                                    end
                                                end
                                            end
                                        end
                                    end
                                else
                                    drop
                                end
                            else hb @ not hp @ not and if
                                # typedef TYPE NAME; : the last word is the name
                                dl @
                                while dup 0 > if d @ over + 1 - c@ c-word? else 0 end do 1 - end
                                with ns in
                                    ns @ dl @ < ns @ 0 > and if d @ ns @ + c@ c-alpha? else 0 end if
                                        d @ c@ c-alpha?
                                        with ok in
                                            ns @ for
                                                d @ ns @ + r@ - c@
                                                dup c-word? over ' ' == or swap '*' == or not if
                                                    ok 0 !
                                                end
                                            end
                                            ns @
                                            while dup 0 > if d @ over + 1 - c@ ' ' == else 0 end do 1 - end
                                            dup
                                            while dup 0 > if d @ over + 1 - c@ '*' == else 0 end do 1 - end
                                            with tl stars in
                                                stars @ for
                                                    d @ stars @ + r@ - c@ '*' == if
                                                        ok 0 !
                                                    end
                                                end
                                                ok @ tl @ 0 > and if
                                                    tdefs ntdefs d @ ns @ + dl @ ns @ - d @ tl @ c-trim map-set
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            end
                            end
                        end
                    end
                end
                a @ n @ t @ 1 + "typedef " find-str t swap !
            end
        end
    end
end

# addr n -- addr' n' 1, or 0 0 0: a __name the header typedefs: its type
# (followed through other typedefs; void * for a built-in like
# __builtin_va_list); another __name is left out (0)
word c-resolve
    0
    with a n seen in
        while seen @ 16 < if tdefs ntdefs a @ n @ map-get else 0 end dup do
            dup 16 + @ a swap ! 24 + @ n swap !
            seen seen @ 1 + !
        end
        drop
        seen @ 0 == if 0 0 0 ret end
        a @ n @ "__" starts? if "void *" 1 ret end
        a @ n @ 1
    end
end

# addr n -- addr' n': GCC's extensions taken out: `__name((...))`, then
# each `__name` (also in a word) but one the header typedefs, which
# stands for its type
word c-strip
    cs-free @ 0
    with a n start i in
        while i @ n @ < do
            a @ n @ i @ byte-at '_' == a @ n @ i @ 1 + byte-at '_' == and if
                i @ 2 +
                while dup n @ < if a @ over + c@ c-word? else 0 end do 1 + end
                dup
                while dup n @ < if a @ over + c@ ' ' == else 0 end do 1 + end
                with j k in
                    a @ n @ k @ byte-at '(' == a @ n @ k @ 1 + byte-at '(' == and if
                        a @ n @ k @ 2 + ')' find-byte
                        dup 0 >= if a @ n @ 2 pick 1 + byte-at ')' == else 0 end if
                            2 + i swap !
                            continue
                        end
                        drop
                    end
                    a @ i @ + j @ i @ - cs-str
                    i j @ !
                end
                continue
            end
            a @ i @ + c@ cs-byte
            i i @ 1 + !
        end
        start @ cs-done
    end
    over over c-typedefs
    cs-free @ 0
    with t m start i in
        while i @ m @ < do
            t @ m @ i @ byte-at '_' == t @ m @ i @ 1 + byte-at '_' == and if
                i @ 2 +
                while dup m @ < if t @ over + c@ c-word? else 0 end do 1 + end
                dup
                while dup m @ < if t @ over + c@ ' ' == else 0 end do 1 + end
                with j k in
                    t @ i @ + j @ i @ -
                    with na nn in
                        t @ m @ k @ byte-at '(' == tdefs ntdefs na @ nn @ map-get 0 == and if
                            # (a function's name, __asprintf)
                            na @ nn @ cs-str
                        else
                            na @ nn @ c-resolve if
                                cs-str
                            else
                                drop drop
                            end
                        end
                    end
                    i j @ !
                end
                continue
            end
            t @ i @ + c@ cs-byte
            i i @ 1 + !
        end
        start @ cs-done
    end
end

# addr n -- flag: an API macro (as RLAPI: 3 or more uppercase letters,
# digits and _), but FILE, DIR, EOF, NULL and BOOL
word c-api-macro?
    with a n in
        n @ 3 < if 0 ret end
        a @ c@ dup 'A' >= swap 'Z' <= and a @ c@ '_' == or not if 0 ret end
        n @ 1 - for
            a @ n @ + r@ - c@
            with c in
                c @ 'A' >= c @ 'Z' <= and c @ digit? or c @ '_' == or not if 0 ret end
            end
        end
        a @ n @ "FILE" s= a @ n @ "DIR" s= or a @ n @ "EOF" s= or a @ n @ "NULL" s= or
        a @ n @ "BOOL" s= or not
    end
end

# ntoks stars -- addr n: a declaration's return type: its words but the
# last (and extern, static, inline and API macros), the stars after them;
# int for none
word c-ret-type
    cs-free @
    with nt stars start in
        nt @ 1 - 0 max
        with cnt in
            cnt @ for
                cnt @ r@ - cword
                with w wn in
                    w @ wn @ "extern" s= w @ wn @ "static" s= or w @ wn @ "inline" s= or
                    w @ wn @ c-api-macro? or not if
                        cs-free @ start @ > if ' ' cs-byte end
                        w @ wn @ cs-str
                    end
                end
            end
        end
        stars @ 0 > if
            ' ' cs-byte
            stars @ for '*' cs-byte end
        end
        start @ cs-done c-trim
        dup 0 == if
            drop drop "int"
        end
    end
end

# The declarations are written at co-free.

# c --
word co-byte
    co-free @ swap c!
    co-free co-free @ 1 + !
end

# addr n --
word co-str
    with a n in
        n @ for
            a @ n @ + r@ - c@ co-byte
        end
    end
end

# n --: signed, in decimal
word co-dec
    dup 0 < if
        '-' co-byte
        dup 1 63 shl == if
            drop "9223372036854775808" co-str ret
        end
        0 swap -
    end
    dup 9 > if
        dup 10 / co-dec
    end
    10 % '0' + co-byte
end

# addr n --: "extern RET NAME(PARAMS[, ...])" for the declarations of
# preprocessed header text: `RET NAME(PARAMS);`, then those with a
# function-pointer parameter (see c-fnptr-externs)
word c-externs
    1 c-clean c-strip
    0 0
    with t n last p in
        while p @ n @ < do
            begin
                t @ p @ + c@ '(' != if break end
                t @ n @ p @ 1 + ')' find-byte
                dup 0 < if
                    drop n p swap ! break
                end
                dup 1 +
                while t @ n @ 2 pick byte-at ' ' == do 1 + end
                with q k in
                    t @ n @ k @ byte-at ';' != if break end
                    # (the run of word characters, spaces and stars before it)
                    p @
                    while dup last @ > if t @ over + 1 - c@ dup c-word? over ' ' == or swap '*' == or else 0 end do
                        1 -
                    end
                    while dup p @ < if t @ over + c@ c-word? not else 0 end do 1 + end
                    with s0 in
                        p @ s0 @ - 2 < if break end
                        last k @ 1 + !
                        t @ s0 @ + p @ s0 @ - c-trim
                        t @ p @ + 1 + q @ p @ - 1 - c-trim
                        p k @ !
                        with pa pn ra rn in
                            ra @ rn @ 0 "..." find-str
                            with dots in
                                dots @ 0 >= if
                                    dots @
                                    with cut in
                                        begin
                                            cut @ 0 > if ra @ cut @ + 1 - c@ dup ' ' == swap ',' == or else 0 end
                                            not if break end
                                            ra @ cut @ + 1 - c@ ',' == if
                                                cut cut @ 1 - ! break
                                            end
                                            cut cut @ 1 - !
                                        again
                                        while cut @ 0 > if ra @ cut @ + 1 - c@ ' ' == else 0 end do
                                            cut cut @ 1 - !
                                        end
                                        rn cut @ !
                                    end
                                end
                                pa @ pn @ split-words
                                with nt in
                                    nt @ 2 >= if 0 cword "typedef" s= not else 0 end if
                                        nt @ 1 - cword 0
                                        with la ln stars in
                                            while stars @ ln @ < if la @ stars @ + c@ '*' == else 0 end do
                                                stars stars @ 1 + !
                                            end
                                            la @ stars @ + ln @ stars @ - c-ident? if
                                                "extern " co-str
                                                nt @ stars @ c-ret-type co-str
                                                ' ' co-byte
                                                la @ stars @ + ln @ stars @ - co-str
                                                '(' co-byte
                                                rn @ 0 == ra @ rn @ "void" s= or if
                                                    "void" co-str
                                                else
                                                    ra @ rn @ co-str
                                                end
                                                dots @ 0 >= if ", ..." co-str end
                                                ")\n" co-str
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                break
            again
            p p @ 1 + !
        end
        t @ n @ c-fnptr-externs
    end
end

# addr n --: the declarations with a function-pointer parameter (`void
# qsort(void *, size_t, size_t, int (*)(const void *, const void *))`),
# such a parameter a void *
word c-fnptr-externs
    0 0 0 0
    with t n start paren brace i in
        while i @ n @ < do
            t @ i @ + c@
            with ch in
                ch @ '{' == if
                    brace brace @ 1 + !
                else ch @ '}' == if
                    brace brace @ 1 - 0 max !
                    brace @ 0 == if
                        t @ start @ + i @ 1 + start @ - c-fnptr-decl
                        start i @ 1 + !
                    end
                else ch @ '(' == if
                    paren paren @ 1 + !
                else ch @ ')' == if
                    paren paren @ 1 - 0 max !
                else ch @ ';' == paren @ 0 == and brace @ 0 == and if
                    t @ start @ + i @ start @ - c-fnptr-decl
                    start i @ 1 + !
                end
            end
            i i @ 1 + !
        end
    end
end

# addr n --: one declaration, for c-fnptr-externs
word c-fnptr-decl
    c-trim
    with d dn in
        d @ dn @ 0 '{' find-byte 0 >= d @ dn @ 0 '}' find-byte 0 >= or if ret end
        d @ dn @ 0 '(' find-byte
        with op in
            op @ 0 < if ret end
            op @ 1 +
            while d @ dn @ 2 pick byte-at ' ' == do 1 + end
            d @ dn @ rot byte-at '*' == if ret end
            0 -1 op @
            with depth close q in
                while q @ dn @ < do
                    d @ q @ + c@
                    dup '(' == if
                        depth depth @ 1 + !
                    end
                    ')' == if
                        depth depth @ 1 - !
                        depth @ 0 == if
                            close q @ ! break
                        end
                    end
                    q q @ 1 + !
                end
                close @ 0 < if ret end
                close @ 1 +
                with r in
                    while r @ dn @ < do
                        d @ r @ + c@ c-space? not if ret end
                        r r @ 1 + !
                    end
                end
                d @ op @ + 1 + close @ op @ - 1 -
                with pa pn in
                    pa @ pn @ 0 '(' find-byte 0 < if ret end
                    d @ op @ split-words
                    with nt in
                        nt @ 2 < if ret end
                        0 cword "typedef" s= if ret end
                        nt @ 1 - cword 0
                        with la ln stars in
                            while stars @ ln @ < if la @ stars @ + c@ '*' == else 0 end do
                                stars stars @ 1 + !
                            end
                            la @ stars @ + ln @ stars @ - c-ident? not if ret end
                            # (the parameters, split at the commas outside parentheses)
                            nt @ stars @ c-ret-type
                            0 0 0 0
                            with rta rtn pd ps np variadic in
                                pn @ for
                                    pn @ r@ - 
                                    with j in
                                        pa @ j @ + c@
                                        dup '(' == if pd pd @ 1 + ! end
                                        dup ')' == if pd pd @ 1 - ! end
                                        ',' == pd @ 0 == and if
                                            pa @ ps @ + j @ ps @ - c-trim cparts np @ 16 * + dup 8 + rot ! swap !
                                            np np @ 1 + !
                                            ps j @ 1 + !
                                        end
                                    end
                                end
                                pa @ ps @ + pn @ ps @ - c-trim cparts np @ 16 * + dup 8 + rot ! swap !
                                np np @ 1 + !
                                cparts np @ 1 - 16 * + dup @ swap 8 + @ "..." s= if
                                    variadic 1 ! np np @ 1 - !
                                end
                                "extern " co-str rta @ rtn @ co-str ' ' co-byte
                                la @ stars @ + ln @ stars @ - co-str '(' co-byte
                                co-free @
                                np @ for
                                    np @ r@ -
                                    with j in
                                        j @ 0 > if ", " co-str end
                                        cparts j @ 16 * + dup @ swap 8 + @
                                        over over 0 '(' find-byte 0 >= if
                                            drop drop "void *"
                                        end
                                        co-str
                                    end
                                end
                                co-free @ == if "void" co-str end
                                variadic @ if ", ..." co-str end
                                ")\n" co-str
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---- C constant expressions (enums and #defines): as l2c's: literals
# (decimal, 0x, 0b, 0 octal, u/l suffixes, characters), names with known
# values, unary - + ~ !, the binary operators, parentheses and integer
# casts; 64-bit arithmetic.  The tokens are in ctoks (kind 0 number, 1
# name, 2 operator; its value, or its text's address and length).

# addr n -- value 1, or 0 0
word c-int-literal
    with a n in
        while n @ 0 > if a @ n @ + 1 - c@ dup 'u' == over 'U' == or over 'l' == or swap 'L' == or else 0 end do
            n n @ 1 - !
        end
        n @ 0 == if 0 0 ret end
        10 a @ n @
        with base da dn in
            n @ 2 >= if a @ c@ '0' == else 0 end
            n @ 2 >= if a @ 1 + c@ else 0 end
            with z c1 in
                z @ c1 @ 'x' == c1 @ 'X' == or and if
                    base 16 ! da a @ 2 + ! dn n @ 2 - !
                else z @ c1 @ 'b' == c1 @ 'B' == or and if
                    base 2 ! da a @ 2 + ! dn n @ 2 - !
                else n @ 1 > a @ c@ '0' == and if
                    base 8 ! da a @ 1 + ! dn n @ 1 - !
                end
            end
            dn @ 0 == if 0 0 ret end
            0
            with v in
                dn @ for
                    da @ dn @ + r@ - c@ digit-value
                    dup base @ >= if
                        drop 0 0 ret
                    end
                    dup v @ base @ fits? not if
                        drop 0 0 ret
                    end
                    v v @ base @ * rot + !
                end
                v @ 1
            end
        end
    end
end

# kind value addr n --
word ctok-push
    nctoks @ 32 * ctoks +
    with k v a n e in
        e @ k @ ! e @ 8 + v @ ! e @ 16 + a @ ! e @ 24 + n @ !
    end
    nctoks nctoks @ 1 + !
end

# addr n -- flag: the expression's tokens
word c-tokens
    nctoks 0 !
    0
    with x len i in
        while i @ len @ < do
            x @ len @ i @ byte-at
            with ch in
                ch @ c-space? ch @ 0 != and if
                    i i @ 1 + ! continue
                end
                ch @ digit? if
                    i @
                    while dup len @ < if x @ over + c@ c-word? else 0 end do 1 + end
                    with j in
                        x @ len @ j @ byte-at '.' == if 0 ret end
                        x @ i @ + j @ i @ - c-int-literal not if drop 0 ret end
                        0 swap 0 0 ctok-push
                        i j @ !
                    end
                    continue
                end
                ch @ '\'' == if
                    x @ len @ i @ 1 + byte-at '\\' == i @ 2 + len @ < and if
                        x @ len @ i @ 2 + byte-at
                        with esc in
                            esc @ 'x' == if
                                i @ 3 +
                                while dup len @ < if x @ over + c@ digit-value 16 < else 0 end do 1 + end
                                with j in
                                    j @ i @ 3 + == j @ len @ >= or if 0 ret end
                                    x @ j @ + c@ '\'' != if 0 ret end
                                    0
                                    j @ i @ 3 + - for
                                        16 * x @ j @ + r@ - c@ digit-value +
                                    end
                                    0xff band
                                    0 swap 0 0 ctok-push
                                    i j @ 1 + !
                                end
                                continue
                            end
                            -1
                            esc @ 'n' == if drop 10 end
                            esc @ 't' == if drop 9 end
                            esc @ 'r' == if drop 13 end
                            esc @ '0' == if drop 0 end
                            esc @ '\\' == if drop 92 end
                            esc @ '\'' == if drop 39 end
                            esc @ '"' == if drop 34 end
                            esc @ 'a' == if drop 7 end
                            esc @ 'b' == if drop 8 end
                            esc @ 'f' == if drop 12 end
                            esc @ 'v' == if drop 11 end
                            with v in
                                v @ 0 < if 0 ret end
                                i @ 3 + len @ >= if 0 ret end
                                x @ i @ 3 + + c@ '\'' != if 0 ret end
                                0 v @ 0 0 ctok-push
                                i i @ 4 + !
                            end
                        end
                        continue
                    end
                    i @ 2 + len @ < if x @ i @ 2 + + c@ '\'' == x @ i @ 1 + + c@ 0x80 < and else 0 end if
                        0 x @ i @ 1 + + c@ 0 0 ctok-push
                        i i @ 3 + !
                        continue
                    end
                    0 ret
                end
                ch @ c-alpha? if
                    i @
                    while dup len @ < if x @ over + c@ c-word? else 0 end do 1 + end
                    with j in
                        1 0 x @ i @ + j @ i @ - ctok-push
                        i j @ !
                    end
                    continue
                end
                i @ 1 + len @ < if
                    x @ i @ + 2
                    with oa on2 in
                        oa @ 2 "<<" s= oa @ 2 ">>" s= or oa @ 2 "<=" s= or oa @ 2 ">=" s= or
                        oa @ 2 "==" s= or oa @ 2 "!=" s= or oa @ 2 "&&" s= or oa @ 2 "||" s= or if
                            2 0 oa @ 2 ctok-push
                            i i @ 2 + !
                            continue
                        end
                    end
                end
                "+-*/%&|^~!()<>" 0 ch @ find-byte 0 >= ch @ 0 != and if
                    2 0 x @ i @ + 1 ctok-push
                    i i @ 1 + !
                    continue
                end
                0 ret
            end
        end
        1
    end
end

# addr n -- prec: a binary operator's (0: none)
word c-prec
    with a n in
        a @ n @ "||" s= if 1 ret end
        a @ n @ "&&" s= if 2 ret end
        a @ n @ "|" s= if 3 ret end
        a @ n @ "^" s= if 4 ret end
        a @ n @ "&" s= if 5 ret end
        a @ n @ "==" s= a @ n @ "!=" s= or if 6 ret end
        a @ n @ "<" s= a @ n @ ">" s= or a @ n @ "<=" s= or a @ n @ ">=" s= or if 7 ret end
        a @ n @ "<<" s= a @ n @ ">>" s= or if 8 ret end
        a @ n @ "+" s= a @ n @ "-" s= or if 9 ret end
        a @ n @ "*" s= a @ n @ "/" s= or a @ n @ "%" s= or if 10 ret end
        0
    end
end

# i -- entry
word ctok 32 * ctoks + end

# addr n -- flag: the operator at cpos is this one
word c-op-is?
    with a n in
        cpos @ nctoks @ < if
            cpos @ ctok
            with e in
                e @ @ 2 == e @ 16 + @ e @ 24 + @ a @ n @ s= and
            end
        else
            0
        end
    end
end

# addr n -- flag: a word of an integer cast
word c-cast-word?
    with a n in
        a @ n @ "int" s= a @ n @ "long" s= or a @ n @ "short" s= or a @ n @ "char" s= or
        a @ n @ "unsigned" s= or a @ n @ "signed" s= or a @ n @ "const" s= or a @ n @ "volatile" s= or
        a @ n @ "float" s= or a @ n @ "double" s= or a @ n @ "void" s= or a @ n @ "_Bool" s= or
        a @ n @ "bool" s= or
        n @ 2 >= if a @ n @ + 2 - 2 "_t" s= else 0 end or
    end
end

# -- value
word c-unary
    cfail @ cpos @ nctoks @ >= or if
        cfail 1 ! 0 ret
    end
    cpos @ ctok
    cpos cpos @ 1 + !
    with e in
        e @ @ 0 == if e @ 8 + @ ret end
        e @ @ 1 == if
            cenv ncenv e @ 16 + @ e @ 24 + @ map-get
            dup 0 == if
                cfail 1 ! ret
            end
            16 + @ ret
        end
        e @ 16 + @ e @ 24 + @
        with oa on2 in
            oa @ on2 @ "-" s= if 0 c-unary - ret end
            oa @ on2 @ "+" s= if c-unary ret end
            oa @ on2 @ "~" s= if c-unary -1 swap - ret end
            oa @ on2 @ "!" s= if c-unary 0 == ret end
            oa @ on2 @ "(" s= if
                cpos @
                while dup nctoks @ < if dup ctok dup @ 1 == if dup 16 + @ swap 24 + @ c-cast-word? else drop 0 end else 0 end do
                    1 +
                end
                with close in
                    close @ cpos @ > close @ nctoks @ < and if
                        close @ ctok dup @ 2 == swap dup 16 + @ swap 24 + @ ")" s= and if
                            cpos close @ 1 + !
                            c-unary ret
                        end
                    end
                end
                1 c-binary
                ")" c-op-is? not if
                    cfail 1 ! drop 0 ret
                end
                cpos cpos @ 1 + !
                ret
            end
        end
        cfail 1 !
        0
    end
end

# a b -- a>>b, arithmetic
word c-sar
    with a b in
        a @ 0 < if
            -1 a @ - b @ shr -1 swap -
        else
            a @ b @ shr
        end
    end
end

# min -- value
word c-binary
    c-unary
    with minp left in
        begin
            cfail @ not cpos @ nctoks @ < and if cpos @ ctok @ 2 == else 0 end not if break end
            cpos @ ctok dup 16 + @ swap 24 + @
            with oa on2 in
                oa @ on2 @ c-prec
                with prec in
                    prec @ 0 == prec @ minp @ < or if break end
                    cpos cpos @ 1 + !
                    prec @ 1 + c-binary
                    cfail @ if drop 0 ret end
                    left @
                    with b a in
                        oa @ on2 @ "/" s= oa @ on2 @ "%" s= or if
                            b @ 0 == if cfail 1 ! 0 ret end
                            a @ 1 63 shl == b @ -1 == and if
                                oa @ c@ '/' == if a @ else 0 end
                            else
                                oa @ c@ '/' == if a @ b @ / else a @ b @ % end
                            end
                            left swap !
                        else oa @ on2 @ "<<" s= oa @ on2 @ ">>" s= or if
                            b @ 0 < b @ 63 > or if cfail 1 ! 0 ret end
                            oa @ c@ '<' == if a @ b @ shl else a @ b @ c-sar end
                            left swap !
                        else
                            oa @ on2 @ "+" s= if a @ b @ + end
                            oa @ on2 @ "-" s= if a @ b @ - end
                            oa @ on2 @ "*" s= if a @ b @ * end
                            oa @ on2 @ "&" s= if a @ b @ band end
                            oa @ on2 @ "|" s= if a @ b @ bor end
                            oa @ on2 @ "^" s= if a @ b @ bor a @ b @ band - end
                            oa @ on2 @ "==" s= if a @ b @ == end
                            oa @ on2 @ "!=" s= if a @ b @ != end
                            oa @ on2 @ "<" s= if a @ b @ < end
                            oa @ on2 @ ">" s= if a @ b @ > end
                            oa @ on2 @ "<=" s= if a @ b @ <= end
                            oa @ on2 @ ">=" s= if a @ b @ >= end
                            oa @ on2 @ "&&" s= if a @ 0 != b @ 0 != and end
                            oa @ on2 @ "||" s= if a @ 0 != b @ 0 != or end
                            left swap !
                        end
                    end
                end
            end
        again
        left @
    end
end

# addr n -- value 1, or 0 0: the expression's value (names from cenv)
word c-eval
    c-tokens not if 0 0 ret end
    cpos 0 ! cfail 0 !
    1 c-binary
    cfail @ not cpos @ nctoks @ == and if
        1
    else
        drop 0 0
    end
end

# raw-addr raw-n --: the header's own object-like `#define NAME VALUE`s
# with an integer value: in cenv, their names in order in dnames
word c-define-values
    ndnames 0 !
    cs-free @ 0
    with a n start i in
        # (lines joined at a \ before their end)
        while i @ n @ < do
            a @ n @ i @ byte-at '\\' == a @ n @ i @ 1 + byte-at '\r' == and a @ n @ i @ 2 + byte-at '\n' == and if
                ' ' cs-byte i i @ 3 + ! continue
            end
            a @ n @ i @ byte-at '\\' == a @ n @ i @ 1 + byte-at '\n' == and if
                ' ' cs-byte i i @ 2 + ! continue
            end
            a @ i @ + c@ cs-byte
            i i @ 1 + !
        end
        start @ cs-done
        cs-free @ 0
        with j jn start2 k in
            # (comments taken out)
            while k @ jn @ < do
                j @ jn @ k @ byte-at '/' == j @ jn @ k @ 1 + byte-at '*' == and if
                    j @ jn @ k @ 2 + "*/" find-str
                    dup 0 >= if
                        ' ' cs-byte 2 + k swap ! continue
                    end
                    drop
                end
                j @ k @ + c@ cs-byte
                k k @ 1 + !
            end
            start2 @ cs-done
            0
            with t tn p in
                while p @ tn @ <= do
                    t @ tn @ p @ '\n' find-byte
                    dup 0 < if drop tn @ end
                    with eol in
                        t @ p @ + eol @ p @ - c-define-line
                        p eol @ 1 + !
                    end
                end
            end
        end
    end
end

# addr n --: one line, for c-define-values
word c-define-line
    0
    with a n q in
        while a @ n @ q @ byte-at dup ' ' == swap 9 == or do q q @ 1 + ! end
        a @ n @ q @ byte-at '#' != if ret end
        q q @ 1 + !
        while a @ n @ q @ byte-at dup ' ' == swap 9 == or do q q @ 1 + ! end
        a @ q @ + n @ q @ - "define" starts? not if ret end
        a @ n @ q @ 6 + byte-at dup ' ' == swap 9 == or not if ret end
        q q @ 6 + !
        while a @ n @ q @ byte-at dup ' ' == swap 9 == or do q q @ 1 + ! end
        a @ n @ q @ byte-at c-alpha? not if ret end
        q @
        while a @ n @ q @ byte-at c-word? do q q @ 1 + ! end
        a @ over + q @ rot -
        with na nn in
            a @ n @ q @ byte-at '(' == if ret end
            a @ q @ + n @ q @ -
            with ra rn in
                ra @ rn @ 0 "//" find-str
                dup 0 >= if rn swap ! else drop end
                ra @ rn @ c-trim
                with va vn in
                    vn @ 0 > if cenv ncenv na @ nn @ map-get 0 == else 0 end if
                        va @ vn @ c-eval if
                            with v in
                                cenv ncenv na @ nn @ v @ 0 map-set
                                dnames ndnames @ 16 * + dup 8 + nn @ ! na @ !
                                ndnames ndnames @ 1 + !
                            end
                        else
                            drop
                        end
                    end
                end
            end
        end
    end
end

# addr n -- flag: a name cimport may make a const: not _x, not an L2
# keyword or control word
word c-const-name?
    with a n in
        a @ c@ '_' == if 0 ret end
        a @ n @ ":asm" s= a @ n @ ":py" s= or a @ n @ "[" s= or a @ n @ "]" s= or
        a @ n @ "callback" s= or a @ n @ "const" s= or a @ n @ "end" s= or a @ n @ "extern" s= or
        a @ n @ "import" s= or a @ n @ "priority" s= or a @ n @ "ret" s= or a @ n @ "word" s= or
        a @ n @ "{" s= or
        a @ n @ "if" s= or a @ n @ "else" s= or a @ n @ "for" s= or a @ n @ "while" s= or
        a @ n @ "do" s= or a @ n @ "begin" s= or a @ n @ "again" s= or a @ n @ "break" s= or
        a @ n @ "continue" s= or a @ n @ "match" s= or
        not
    end
end

# addr n value --: "priority -1 const NAME VALUE", once a name
word c-put-const
    with a n v in
        a @ n @ c-const-name? if
            cemitted ncemitted a @ n @ map-get 0 == if
                cemitted ncemitted a @ n @ 0 0 map-set
                "priority -1 const " co-str a @ n @ co-str ' ' co-byte v @ co-dec '\n' co-byte
            end
        end
    end
end

# raw-addr raw-n header-addr header-n --: the consts: the enums' values
# (in the header and what it includes), then the header's own #defines
word c-consts
    ncenv 0 ! ncemitted 0 !
    with ra rn ha hn in
        ra @ rn @ c-define-values
        ha @ hn @ 1 c-clean
    end
    0
    with t n i in
        while i @ 4 + n @ <= do
            begin
                t @ i @ + 4 "enum" s= not if break end
                i @ 0 > if t @ i @ + 1 - c@ c-word? else 0 end if break end
                i @ 4 +
                with k in
                    t @ n @ k @ byte-at ' ' == if k k @ 1 + ! end
                    t @ n @ k @ byte-at c-alpha? if
                        while t @ n @ k @ byte-at c-word? do k k @ 1 + ! end
                    end
                    t @ n @ k @ byte-at ' ' == if k k @ 1 + ! end
                    t @ n @ k @ byte-at '{' != if break end
                    k @ 1 +
                    while t @ n @ 2 pick byte-at dup '}' != swap '{' != and over n @ < and do 1 + end
                    with close in
                        t @ n @ close @ byte-at '}' != if break end
                        i close @ !
                        t @ k @ + 1 + close @ k @ - 1 - c-enum-body
                    end
                end
                break
            again
            i i @ 1 + !
        end
    end
    ndnames @ for
        dnames ndnames @ r@ - 16 * + dup @ swap 8 + @
        with na nn in
            na @ nn @ cenv ncenv na @ nn @ map-get 16 + @ c-put-const
        end
    end
end

# addr n --: an enum's body: its names and values
word c-enum-body
    1 0 0 0
    with a n first known prev p in
        begin
            a @ n @ p @ ',' find-byte
            dup 0 < if drop n @ end
            with comma in
                a @ p @ + comma @ p @ - c-trim
                with ia in2 in
                    in2 @ 0 > if
                        ia @ in2 @ 0 '=' find-byte
                        0
                        with eq value in
                            eq @ 0 >= if
                                ia @ eq @ c-trim
                                ia @ eq @ + 1 + in2 @ eq @ - 1 - c-eval
                                if value swap ! 1 else drop 0 end known swap !
                            else
                                ia @ in2 @
                                first @ if
                                    known 1 ! value 0 !
                                else known @ if
                                    value prev @ 1 + !
                                end
                            end
                            first 0 !
                            prev value @ !
                            with na nn in
                                na @ nn @ c-ident? not if
                                    known 0 !
                                else known @ if
                                    cenv ncenv na @ nn @ map-get 0 == if
                                        cenv ncenv na @ nn @ value @ 0 map-set
                                    end
                                    na @ nn @ value @ c-put-const
                                end
                            end
                        end
                    end
                end
                comma @ n @ >= if break end
                p comma @ 1 + !
            end
        again
    end
end

# addr n -- addr' n': the cfield type of a C type ("ptr" for another)
word c-field-type
    with a n in
        a @ n @ "char" s= a @ n @ "signed char" s= or a @ n @ "int8_t" s= or if "i8" ret end
        a @ n @ "unsigned char" s= a @ n @ "uint8_t" s= or if "u8" ret end
        a @ n @ "short" s= a @ n @ "short int" s= or a @ n @ "int16_t" s= or if "i16" ret end
        a @ n @ "unsigned short" s= a @ n @ "uint16_t" s= or if "u16" ret end
        a @ n @ "int" s= a @ n @ "int32_t" s= or if "i32" ret end
        a @ n @ "unsigned int" s= a @ n @ "unsigned" s= or a @ n @ "uint32_t" s= or if "u32" ret end
        a @ n @ "long" s= a @ n @ "long int" s= or a @ n @ "long long" s= or
        a @ n @ "ssize_t" s= or a @ n @ "int64_t" s= or if "i64" ret end
        a @ n @ "unsigned long" s= a @ n @ "unsigned long long" s= or a @ n @ "size_t" s= or
        a @ n @ "uint64_t" s= or if "u64" ret end
        a @ n @ "float" s= if "f32" ret end
        a @ n @ "double" s= if "f64" ret end
        "ptr"
    end
end

# addr n -- flag
word c-field-qualifier?
    with a n in
        a @ n @ "const" s= a @ n @ "volatile" s= or a @ n @ "static" s= or
        a @ n @ "register" s= or a @ n @ "restrict" s= or a @ n @ "_Atomic" s= or
    end
end

# from count -- addr n: words from..count-1 split, their qualifiers left
# out, joined by spaces (in the scratch)
word c-join-type
    cs-free @
    with from cnt start in
        cnt @ from @ - 0 max for
            cnt @ r@ - cword
            with w wn in
                w @ wn @ c-field-qualifier? not if
                    cs-free @ start @ > if ' ' cs-byte end
                    w @ wn @ cs-str
                end
            end
        end
        start @ cs-done
    end
end

# addr n -- name-addr name-len 1, or 0 0 0: `( * name )` in a declaration
# (a function pointer)
word c-fnptr-name
    0
    with d n p in
        begin
            d @ n @ p @ '(' find-byte
            dup 0 < if drop 0 0 0 ret end
            dup p swap 1 + !
            1 +
            d @ n @ 2 pick byte-at ' ' == if 1 + end
            d @ n @ 2 pick byte-at '*' != if drop continue end
            1 +
            d @ n @ 2 pick byte-at ' ' == if 1 + end
            d @ n @ 2 pick byte-at c-alpha? not if drop continue end
            dup
            while d @ n @ 2 pick byte-at c-word? do 1 + end
            with ns ne in
                ne @
                d @ n @ 2 pick byte-at ' ' == if 1 + end
                d @ n @ rot byte-at ')' == if
                    d @ ns @ + ne @ ns @ - 1 ret
                end
            end
        again
    end
end

# addr n -- pos: where a trailing run of [N] groups starts (-1: none)
word c-array-suffix
    0
    with d n f in
        begin
            d @ n @ f @ '[' find-byte
            dup 0 < if ret end
            dup f swap 1 + !
            dup 1 0
            with first p ok groups in
                while p @ n @ < do
                    d @ p @ + c@ '[' != if ok 0 ! break end
                    p @ 1 +
                    while dup n @ < if d @ over + c@ dup '[' != swap ']' != and else 0 end do 1 + end
                    dup n @ >= if drop ok 0 ! break end
                    d @ over + c@ ']' != if drop ok 0 ! break end
                    groups groups @ 1 + !
                    1 + p swap !
                    d @ n @ p @ byte-at ' ' == if p p @ 1 + ! end
                end
                ok @ groups @ 0 > and if first @ ret end
            end
        again
    end
end

# addr n --: the declarations of a declaration with commas (int x, *y),
# one each, in cdecls (address, length); -- count
word c-split-declarators
    with d n in
        d @ n @ 0 ',' find-byte 0 < d @ n @ 0 '(' find-byte 0 >= or if
            cdecls d @ ! cdecls 8 + n @ ! 1 ret
        end
        # (the parts, trimmed)
        0 0
        with np p in
            begin
                d @ n @ p @ ',' find-byte
                dup 0 < if drop n @ end
                with comma in
                    d @ p @ + comma @ p @ - c-trim
                    cparts np @ 16 * + dup 8 + rot ! swap !
                    np np @ 1 + !
                    comma @ n @ >= if break end
                    p comma @ 1 + !
                end
            again
            cparts dup @ swap 8 + @
            with fa fn in
                fa @ fn @ split-words
                dup 2 < if
                    drop cdecls d @ ! cdecls 8 + n @ ! 1 ret
                end
                0 swap 1 - c-join-words
                with ba bn in
                    cdecls fa @ ! cdecls 8 + fn @ !
                    1
                    np @ 1 - for
                        np @ r@ -
                        cparts swap 16 * + dup @ swap 8 + @
                        with pa pn in
                            pn @ 0 > if
                                cs-free @
                                ba @ bn @ cs-str ' ' cs-byte pa @ pn @ cs-str
                                cs-done
                                with ca cn in
                                    dup 16 * cdecls + dup ca @ ! 8 + cn @ !
                                    1 +
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# from count -- addr n: words from..count-1 split, joined by spaces
word c-join-words
    cs-free @
    with from cnt start in
        cnt @ from @ - 0 max for
            cnt @ r@ - cword
            cs-free @ start @ > if ' ' cs-byte end
            cs-str
        end
        start @ cs-done
    end
end

# addr n --: a struct's or union's fields as " cfield NAME TYPE" text (at
# co-free)
word c-struct-fields
    cunit-size 0 ! cunit-bits 0 ! cbits-no 0 !
    0
    with b n p in
        begin
            b @ n @ p @ ';' find-byte
            dup 0 < if drop n @ end
            with semi in
                b @ p @ + semi @ p @ - c-trim
                c-split-declarators
                # (cdecls is overwritten by nested calls: copied first)
                with nd in
                    nd @ for
                        cdecls nd @ r@ - 16 * + dup @ swap 8 + @
                        cdecls2 nd @ r@ - 16 * + dup 8 + rot ! swap !
                    end
                    nd @ for
                        cdecls2 nd @ r@ - 16 * + dup @ swap 8 + @
                        with d dn in
                            dn @ 0 > if
                                d @ dn @ c-field-decl
                            end
                        end
                    end
                end
                semi @ n @ >= if break end
                p semi @ 1 + !
            end
        again
    end
end

# addr n --: one field's declaration, for c-struct-fields: bit-fields (a
# _bitsN field for each run of them in one unit), function pointers
# (ptr), arrays (a count), pointers, nested structs and scalars
word c-field-decl
    with d dn in
        d @ dn @ c-fnptr-name if
            cunit-size 0 !
            " cfield " co-str co-str " ptr" co-str
            ret
        end
        drop drop
        d @ dn @ 0 ':' find-byte
        with colon in
            colon @ 0 >= if
                d @ colon @ + 1 + dn @ colon @ - 1 - c-trim
                with wa wn in
                    wn @ 0 == if cunit-size 0 ! ret end
                    0
                    wn @ for
                        wa @ wn @ + r@ - c@
                        dup digit? not if
                            drop drop cunit-size 0 ! ret
                        end
                        '0' - swap 10 * +
                    end
                end
                d @ colon @ split-words
                with width nt in
                    nt @
                    nt @ 1 > if nt @ 1 - cword c-ident? if 1 - end end
                    0 swap c-join-type c-field-type
                    over over "ptr" s= if drop drop "u32" end
                    with la ln in
                        4
                        la @ ln @ "i8" s= la @ ln @ "u8" s= or if drop 1 end
                        la @ ln @ "i16" s= la @ ln @ "u16" s= or if drop 2 end
                        la @ ln @ "i64" s= la @ ln @ "u64" s= or if drop 8 end
                        with size in
                            size @ 4 == la @ ln @ "i32" s= not and la @ ln @ "u32" s= not and if
                                la "u32" ln swap ! !
                            end
                            width @ 0 == if cunit-size 0 ! ret end
                            cunit-size @ size @ == cunit-bits @ width @ + size @ 8 * <= and if
                                cunit-bits cunit-bits @ width @ + !
                                ret
                            end
                            " cfield _bits" co-str cbits-no @ co-dec ' ' co-byte la @ ln @ co-str
                            cbits-no cbits-no @ 1 + !
                            cunit-size size @ !
                            cunit-bits width @ !
                            ret
                        end
                    end
                end
            end
        end
        cunit-size 0 !
        1 d @ dn @
        with cnt da dl in
            da @ dl @ c-array-suffix
            with arr in
                arr @ 0 >= if
                    da @ arr @ + dl @ arr @ -
                    da @ arr @ c-trim dl swap ! da swap !
                    0 ncenv @
                    with xa xn p saved in
                        ncenv 0 !
                        begin
                            xa @ xn @ p @ '[' find-byte
                            dup 0 < if drop break end
                            xa @ xn @ 2 pick ']' find-byte
                            with op close in
                                xa @ op @ + 1 + close @ op @ - 1 - c-eval
                                drop
                                dup 0 <= if drop 0 end
                                dup 0 == if
                                    drop cnt 0 ! break
                                end
                                cnt @ * cnt swap !
                                p op @ 1 + !
                            end
                        again
                        ncenv saved @ !
                    end
                    cnt @ 0 == if ret end
                end
            end
            da @ dl @ split-words
            with nt in
                nt @ 2 < if ret end
                nt @ 1 - cword
                while dup 0 > if over c@ '*' == else 0 end do 1 - swap 1 + swap end
                with fa fn in
                    fa @ fn @ c-ident? not if ret end
                    da @ dl @ 0 '*' find-byte 0 >= if
                        " cfield " co-str fa @ fn @ co-str " ptr" co-str
                    else
                        0 nt @ 1 - c-join-type
                        # (its first word, but qualifiers)
                        0 0
                        with ta tn in
                            nt @ 1 - for
                                nt @ 1 - r@ - cword
                                with w wn in
                                    ta @ 0 == w @ wn @ c-field-qualifier? not and if
                                        ta w @ ! tn wn @ !
                                    end
                                end
                            end
                            ta @ tn @
                        end
                        with ca cn ta tn in
                            cknown ncknown ca @ cn @ map-get
                            dup 0 != if
                                " cfield " co-str fa @ fn @ co-str " struct " co-str
                                dup 16 + @ swap 24 + @ co-str
                            else
                                drop
                                ta @ tn @ "struct" s= ta @ tn @ "union" s= or not if
                                    " cfield " co-str fa @ fn @ co-str ' ' co-byte
                                    ca @ cn @ c-field-type co-str
                                else
                                    ret
                                end
                            end
                        end
                    end
                    cnt @ 1 > if
                        ' ' co-byte cnt @ co-dec
                    end
                end
            end
        end
    end
end

# addr n --: cstruct and cunion definitions for the header's structs and
# unions with a body and a name (its typedef's, else its tag)
word c-structs
    0 c-clean
    ncknown 0 !
    0
    with t n i in
        while i @ 5 + n @ <= do
            begin
                i @ 6 + n @ <= if t @ i @ + 6 "struct" s= else 0 end
                dup not if t @ i @ + 5 "union" s= else 0 end
                with st un in
                    st @ un @ or not if break end
                    i @ st @ if 6 else 5 end +
                    while t @ n @ 2 pick byte-at ' ' == do 1 + end
                    dup
                    while t @ n @ 2 pick byte-at c-word? do 1 + end
                    with ts te in
                        te @
                        while t @ n @ 2 pick byte-at ' ' == do 1 + end
                        with k in
                            t @ n @ k @ byte-at '{' != if break end
                            t @ n @ k @ 1 + '}' find-byte
                            with close in
                                close @ 0 < if break end
                                close @ 1 +
                                while t @ n @ 2 pick byte-at ' ' == do 1 + end
                                dup
                                while t @ n @ 2 pick byte-at c-word? do 1 + end
                                with als ale in
                                    ale @
                                    while t @ n @ 2 pick byte-at ' ' == do 1 + end
                                    with m in
                                        t @ n @ m @ byte-at ';' != if break end
                                        i m @ !
                                        ale @ als @ > if t @ als @ + ale @ als @ - else t @ ts @ + te @ ts @ - end
                                        with na nn in
                                            nn @ 0 == if break end
                                            na @ c@ '_' == if break end
                                            co-free @
                                            st @ if "cstruct " else "cunion " end co-str na @ nn @ co-str
                                            co-free @
                                            t @ k @ + 1 + close @ k @ - 1 - c-struct-fields
                                            with mark fmark in
                                                co-free @ fmark @ == if
                                                    co-free mark @ !
                                                else
                                                    " end\n" co-str
                                                    te @ ts @ > if
                                                        cs-free @
                                                        st @ if "struct " else "union " end cs-str
                                                        t @ ts @ + te @ ts @ - cs-str
                                                        cs-done
                                                        with ka kn in
                                                            cknown ncknown ka @ kn @ na @ nn @ map-set
                                                        end
                                                    end
                                                    cknown ncknown na @ nn @ na @ nn @ map-set
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                break
            again
            i i @ 1 + !
        end
    end
end

# path-addr path-len raw-addr raw-n -- addr n: the header through the C
# preprocessor (cc -E, by sh -c, as l2c runs it); the raw text when that
# fails or gives nothing
word c-preprocess
    with pa pn ra rn in
        # (the command, then sh's arguments, in the scratch)
        cs-free @
        "cc -E -P '-D__attribute__(x)=' -D__extension__= -D__restrict= '-D__asm__(x)=' '" cs-str
        pa @ pn @ cs-str "' 2>/dev/null" cs-str 0 cs-byte
        cs-free @ "sh" cs-str 0 cs-byte
        cs-free @ "-c" cs-str 0 cs-byte
        cs-free @ "/bin/sh" cs-str 0 cs-byte
        cs-free @ 7 + -8 band cs-free swap !
        cs-free @
        with cmd sh0 c0 path args in
            args @ sh0 @ !
            args @ 8 + c0 @ !
            args @ 16 + cmd @ !
            args @ 24 + 0 !
            cs-free args @ 32 + !
            # pipe, fork; the child's output into the pipe
            cs-free @ 1 22 syscall 0 < if ra @ rn @ ret end
            cs-free @ @ dup 0xffffffff band swap 32 shr
            cs-free cs-free @ 8 + !
            with rfd wfd in
                0 57 syscall
                dup 0 == if
                    drop
                    wfd @ 1 2 33 syscall drop
                    rfd @ 1 3 syscall drop
                    wfd @ 1 3 syscall drop
                    path @ args @ argv argc 1 + 8 * + 3 59 syscall drop
                    127 1 60 syscall
                end
                with pid in
                    wfd @ 1 3 syscall drop
                    pid @ 0 < if
                        rfd @ 1 3 syscall drop
                        ra @ rn @ ret
                    end
                    cs-free @
                    with start in
                        begin
                            rfd @ cs-free @ 1048576 sys-read
                            dup 0 <= if drop break end
                            cs-free @ + cs-free swap !
                        again
                        rfd @ 1 3 syscall drop
                        cs-free @ 8 + -8 band
                        dup 0 !
                        pid @ swap 0 0 4 61 syscall drop
                        cs-free @ 8 + -8 band @ 0xffffffff band
                        start @ cs-done
                        with status oa on in
                            1
                            on @ for
                                oa @ on @ + r@ - c@ c-space? and
                            end
                            status @ 0 != or if
                                ra @ rn @
                            else
                                oa @ on @
                            end
                        end
                    end
                end
            end
        end
    end
end

# The file to import or cimport (the token): -- path-addr path-len fd (fd
# < 0 when it cannot be opened); looked for next to the importing file,
# then as the path says, in stdlib/, in the -I directories, and next to
# l2s and in its stdlib/; never the importing file itself (an import of
# io.sl in a file io.sl means another, further along, as in l2c)
word find-import
    file @ @ file @ @ file @ 8 + @ dir-length open-at not-self
    dup 0 >= if dup shadow-check end
    dup 0 < if
        drop drop drop "" open-at not-self
    end
    dup 0 < if
        drop drop drop "stdlib/" open-at not-self
    end
    nincs @ 2 - for
        dup 0 < if
            drop drop drop
            nincs @ r@ - incs entry dup @ swap 8 + @ open-at not-self
        end
    end
    2 for
        dup 0 < if
            drop drop drop
            2 r@ - incs entry dup @ swap 8 + @ open-at not-self
        end
    end
end

# fd --: the import (the token) found next to its file: an include
# directory's file of that name, another, is hidden by it, told once for
# each file and name (as l2c tells it)
word shadow-check
    tok @ c@ '/' == if drop ret end
    tok-len @ 2 >= if tok @ 2 "./" s= else 0 end if drop ret end
    tok-len @ 3 >= if tok @ 3 "../" s= else 0 end if drop ret end
    file @ 0 == if drop ret end
    file @ @ c@ '<' == if drop ret end
    dup statbuf sys-fstat drop
    statbuf @ statbuf 8 + @
    with fd dev ino in
        # (told before)
        nshadows @ for
            nshadows @ r@ - 24 * shadows +
            with h in
                h @ @ file @ == h @ 8 + @ h @ 16 + @ tok @ tok-len @ s= and if ret end
            end
        end
        0
        with i in
            while i @ nincs @ < do
                i @ 0 == if "" else i @ 1 == if "stdlib/" else
                    i @ nincs @ < if i @ incs entry dup @ swap 8 + @ else 0 0 end
                end end
                # (the include directories as find-import looks in them: "",
                # stdlib/, the -I ones, then l2s's own two)
                i @ 2 >= if drop drop i @ shadow-dir end
                open-at nip nip
                with fd2 in
                    fd2 @ 0 >= if
                        fd2 @ statbuf sys-fstat drop
                        statbuf @ dev @ != statbuf 8 + @ ino @ != or if
                            nshadows @ 24 * shadows +
                            with h in
                                h @ file @ ! h @ 8 + tok @ ! h @ 16 + tok-len @ !
                            end
                            nshadows nshadows @ 1 + !
                            ct-tb-n @
                            with s in
                                "[warn] " tb-append
                                file @ @ c@ '/' != input-dirless @ and file @ main-file @ != and if "./" tb-append end
                                file @ @ file @ 8 + @ tb-shown
                                ": `import " tb-append tok @ tok-len @ tb-append "` finds " tb-append
                                fd @ tb-real-path ", next to it, which hides " tb-append
                                fd2 @ tb-real-path "; rename the local file, or write `import ./" tb-append
                                tok @ tok-len @ tb-append "` if it is the one meant\n" tb-append
                                ct-tb s @ + ct-tb-n @ s @ - notice-out
                                ct-tb-n s @ !
                            end
                            fd2 @ sys-close drop
                            ret
                        end
                        fd2 @ sys-close drop
                    end
                end
                i i @ 1 + !
            end
        end
    end
end

# i -- addr n: the i-th include directory find-import looks in after ""
# and stdlib/ (the -I ones, then l2s's own two)
word shadow-dir
    dup nincs @ < if
        incs entry dup @ swap 8 + @
    else
        nincs @ - incs entry dup @ swap 8 + @
    end
end

inline word nshadows 0x20000b10 end     # the imports told hiding another file
inline word shadows 0x5d350000 end      # (file, name address, length)
inline word input-dirless 0x20000b18 end # the input file's path has no /
inline word main-file 0x20000b20 end    # the input file's entry

# fd --: the real path of the open file, shown as l2c shows it (relative
# to the working directory when it is in it), into ct-tb
word tb-real-path
    ct-tb-n @
    with fd s in
        "/proc/self/fd/" tb-append fd @ tb-dec 0 tb-byte
        ct-tb s @ + ct-tb s @ + 8192 + 4096 3 89 syscall
        with n in
            ct-tb-n s @ !
            n @ 0 > if ct-tb s @ + 8192 + n @ tb-shown end
        end
    end
end

# addr n --: a path, relative to the working directory when it is in it,
# into ct-tb
word tb-shown
    with a n in
        ct-tb ct-tb-n @ + 16384 +
        with c in
            c @ 4096 2 79 syscall 0 > if
                0
                with k in
                    while c @ k @ + c@ 0 != do k k @ 1 + ! end
                    n @ k @ > if a @ k @ c @ k @ s= a @ k @ + c@ '/' == and else 0 end if
                        a @ k @ + 1 + n @ k @ - 1 - tb-append ret
                    end
                end
            end
        end
        a @ n @ tb-append
    end
end

# path-addr path-len fd -- path-addr path-len fd: the file opened, unless it
# is the importing file (then closed: -1)
word not-self
    dup 0 < if
        ret
    end
    file @ 0 == if
        ret
    end
    dup statbuf sys-fstat drop
    statbuf @ file @ 16 + @ == statbuf 8 + @ file @ 24 + @ == and if
        sys-close drop -1
    end
end

# cimport "header.h" [as P]
word compile-cimport
    token
    tok-len @ 0 == if
        "cimport without a header" fail
    end
    # (what it declares is made at the header's name; a union at the byte
    # before it, as l2c places them)
    gen-at tok @ ! gen-at 8 + file @ ! gen-at 16 + tok-line @ ! cimp-q tok @ !
    tok @ c@ '"' == if
        tok tok @ 1 + !
        tok-len tok-len @ 2 - !
    end
    find-import
    dup 0 < if
        import-unresolved
    end
    cs-free cs-base !
    co-free co-base !
    with pa pn fd in
        # (the header's text, read into the scratch)
        cs-free @
        begin
            fd @ cs-free @ 1048576 sys-read
            dup 0 <= if drop break end
            cs-free @ + cs-free swap !
        again
        fd @ sys-close drop
        cs-done
        with ra rn in
            pa @ pn @ ra @ rn @ c-preprocess
            with ta tn in
                ta @ tn @ c-externs
                ta @ tn @ c-structs
                ra @ rn @ ta @ tn @ c-consts
                '\n' co-byte
            end
        end
    end
    # (the declarations, with the externs of priority -1, read next)
    src-free @ co-base
    with start p in
        while p @ co-free @ < do
            co-base co-free @ co-base - p @ co-base - '\n' find-byte
            dup 0 < if drop co-free @ else co-base + 1 + end
            with e in
                p @ e @ p @ - "extern " starts? if
                    "priority -1 " src-append
                end
                p @ e @ p @ - src-append
                p e @ !
            end
        end
        peek-token "as" s= if
            tok-line @
            token
            tok-line @ == if
                token
                alias tok @ ! alias-len tok-len @ !
                start @ src-free @ alias-rename
                alias-len 0 !
            else
                "cimport ... as on lines of their own is not taken" fail
            end
        else
            start @ src-free @
        end
        push-input
    end
end

# ---- Compile-time code ------------------------------------------------------
#
# The words marked immediate or compile-only and the macros whose bodies
# are code run in the compiler, as in l2c's compile-time VM.  A body is
# compiled to operations the first time it runs (two cells each: the
# operation and its argument, see ct-run), and they are run here.  A value
# is two cells too, its kind and its payload:
#
#   0 an integer
#   1 a string: the address of its record (length, bytes, a NUL)
#   2 a list: length, capacity, the address of its values
#   3 a token: its lexeme's record, its line, its file
#   4 Syntax: the record of its text (emit reads it as the text of a macro
#     expansion is read)
#   5 a source cursor: its text's record, position (in code points), the
#     byte there, its path's record
#   6 the address of a local's value
#   7 nil
#
# A word's place in the source (where its body starts, the input's end,
# the line, the file, its operations once compiled, a macro's parameters,
# and the token its body ends with: 0 end, 7 ;) is the record at 104 of
# its entry; at 112 its flags: 1 immediate, 2 a macro of code, 4
# compile-only.

inline word ct-free 0x20000238 end      # compile-time memory's next byte
inline word ct-sp 0x20000240 end        # the data stack (its next value),
inline word ct-floor 0x20000248 end     # the bottom the code running sees,
inline word ct-rp 0x20000250 end        # the return stack and the locals'
inline word ct-lp 0x20000258 end        # frames
inline word cg-base 0x20000260 end      # the body being compiled: its
inline word cg-n 0x20000268 end         # operations and their number,
inline word cg-nloc 0x20000270 end      # its locals' names and the first of
inline word cg-locfloor 0x20000278 end  # them it sees, the cells of its
inline word cg-slots 0x20000280 end     # frame and the ones taken, a
inline word cg-slot 0x20000288 end      # macro's parameters (0: none),
inline word cg-params 0x20000290 end
inline word cg-else 0x20000298 end      # the line of the else whose block
                                        # is read (-1: none),
inline word cg-loop 0x200002a0 end      # the innermost loop (0 none, 1
inline word cg-cont 0x200002a8 end      # while or begin, 2 for), where its
inline word cg-nfix 0x200002b0 end      # continue goes and its breaks
inline word cg-fixfloor 0x200002b8 end
inline word cg-nsegs 0x200002c0 end     # a quotation's parts
inline word ct-args 0x200002c8 end      # the running macro's arguments
inline word ct-eb-n 0x200002d0 end      # the text emitted, not read yet,
inline word ct-tb-n 0x200002d8 end      # text being made, and the lines
inline word ct-data-n 0x200002e0 end    # for the output's data and bss
inline word ct-bss-n 0x200002e8 end
inline word ct-gensym 0x200002f0 end    # gensym's count
inline word ct-eb-base 0x200002f8 end   # where the running word's emitted
                                        # text starts

inline word ct-heap 0x40000000 end      # values (256 MiB)
inline word ct-stack 0x50000000 end
inline word ct-rstack 0x50400000 end
inline word ct-lstack 0x50800000 end
inline word cg-tmp 0x50c00000 end       # bodies being compiled
inline word cg-locs 0x51000000 end      # locals: name, length, cell
inline word cg-fixes 0x51100000 end     # breaks to patch
inline word cg-segs 0x51200000 end      # quotations' parts: kind, value
inline word ct-eb 0x52000000 end
inline word ct-tb 0x53000000 end
inline word ct-data 0x54000000 end
inline word ct-bss 0x55000000 end

word ct-init
    ct-free ct-heap !
    ct-sp ct-stack ! ct-floor ct-stack !
    ct-rp ct-rstack ! ct-lp ct-lstack !
    cg-base cg-tmp !
    cg-else -1 !
end

# n -- addr: n bytes of compile-time memory (kept)
word ct-alloc
    ct-free @ swap
    7 + -8 band ct-free @ + ct-free swap !
end

# addr n byte --
word fill-bytes
    with a n b in
        n @ for
            a @ n @ + r@ - b @ c!
        end
    end
end

# src dst n --
word copy-bytes
    with s d n in
        0
        while dup n @ < do
            dup d @ + over s @ + c@ c!
            1 +
        end
        drop
    end
end

# addr n -- rec: a string's record
word ct-str
    with a n in
        n @ 9 + ct-alloc
        dup n @ !
        a @ over 8 + n @ copy-bytes
        dup 8 + n @ + 0 c!
    end
end

# rec -- addr n
word str-text dup 8 + swap @ end

inline word val@ dup @ swap 8 + @ end

# addr kind payload --
word val!
    with a k v in
        a @ k @ !
        a @ 8 + v @ !
    end
end

# ---- Compile-time values

# kind payload --
word cpush
    ct-sp @ ct-rstack >= if
        "compile-time stack overflow" fail-tok
    end
    ct-sp @ rot rot val!
    ct-sp ct-sp @ 16 + !
end

# -- kind payload
word cpop
    ct-sp @ 16 -
    dup ct-floor @ < if
        underflow
    end
    ct-sp over !
    val@
end

word cpush-int 0 swap cpush end

# kind payload k --: the value popped is not of the kind k (l2c's words:
# an integer popped, else "WORD expects ..., got KIND")
word ct-kind-error
    ct-tb-n @
    with gk gv k s in
        k @ 0 == if
            "[ct-argument-type] expected integer on compile-time stack (got " tb-append gk @ kind-text tb-append
            gk @ 1 == gk @ 3 == or if
                ": " tb-append gk @ 3 == if gv @ @ else gv @ end str-text tb-append
            end
            ")" tb-append
        else
            "[ct-argument-type] " tb-append tb-top-frame " expects " tb-append
            k @ match
                [1] => "a string" [2] => "a list" [3] => "a token" [4] => "Syntax" [5] => "a source cursor"
                [8] => "a map" [9] => "a RewriteHandle" [10] => "a TokenHookHandle"
                [11] => "a definition handle"
                [_] => "another kind of value"
            end
            tb-append ", got " tb-append gk @ kind-text tb-append
        end
        s @ tb-take str-text fail
    end
end

# k -- payload: the top value, of kind k
word cpop-kind
    with k in
        cpop
        with gk gv in
            gk @ k @ != if
                gk @ gv @ k @ ct-kind-error
            end
            gv @
        end
    end
end

word cpop-int 0 cpop-kind end

# -- flag: the top value as a condition (nil false, other values true)
word cpop-flag
    cpop swap
    with v k in
        k @ 0 == if
            v @ 0 != ret
        end
        k @ 7 !=
    end
end

# i -- addr: the value i places below the top (0: the top)
word cslot
    1 + 16 * ct-sp @ swap -
    dup ct-floor @ < if
        underflow
    end
end

# --: compile-time code popped more than the stack holds (as l2c words it:
# a stack built-in's need, else the stack empty, of the word running)
word underflow
    ct-tb-n @
    with s in
        "stack underflow in '" tb-append tb-top-frame "': " tb-append
        cs-n @ 0 > if cs-n @ 1 - 8 * ct-cstack + @ 0x4000000000000000 band else 0 end if
            cs-n @ 1 - 8 * ct-cstack + @ 0x3fffffffffffffff band 40 * ct-locs + dup 24 + @ swap 32 + @
            stack-need dup 0 >= if
                "needs " tb-append tb-dec " value(s), has " tb-append bi-depth @ tb-dec
                s @ tb-take str-text fail
            end
            drop
        end
        "the stack is empty" tb-append
        s @ tb-take str-text fail
    end
end

# addr n -- in: the values a stack built-in takes (-1: not one)
word stack-need
    with a n in
        a @ n @ "dup" s= a @ n @ "drop" s= or a @ n @ "not" s= or a @ n @ "neg" s= or
        a @ n @ "@" s= or a @ n @ "@8" s= or a @ n @ "@16" s= or a @ n @ "@32" s= or if
            1 ret
        end
        a @ n @ "rot" s= if
            3 ret
        end
        a @ n @ "swap" s= a @ n @ "over" s= or a @ n @ "nip" s= or a @ n @ "tuck" s= or
        a @ n @ "+" s= or a @ n @ "-" s= or a @ n @ "*" s= or a @ n @ "/" s= or a @ n @ "mod" s= or
        a @ n @ "=" s= or a @ n @ "!=" s= or a @ n @ "<" s= or a @ n @ ">" s= or a @ n @ "<=" s= or
        a @ n @ ">=" s= or a @ n @ "and" s= or a @ n @ "or" s= or a @ n @ "xor" s= or a @ n @ "shl" s= or
        a @ n @ "shr" s= or a @ n @ "!" s= or a @ n @ "!8" s= or a @ n @ "!16" s= or a @ n @ "!32" s= or if
            2 ret
        end
        -1
    end
end

# kind payload --: the value as Python's repr shows it (as l2c's messages)
word py-repr
    with k v in
        k @ 7 == if "None" tb-append ret end
        k @ 0 == if v @ tb-dec ret end
        k @ 1 == if
            "'" tb-append v @ str-text tb-append "'" tb-append ret
        end
        k @ 2 == if
            "[" tb-append
            0
            with i in
                while i @ v @ @ < do
                    i @ 0 > if ", " tb-append end
                    v @ 16 + @ i @ 16 * + val@ py-repr
                    i i @ 1 + !
                end
            end
            "]" tb-append ret
        end
        k @ kind-text tb-append
    end
end

# --: the name of the innermost word or built-in running at compile time
word tb-top-frame
    cs-n @ 0 == if
        "?" tb-append ret
    end
    cs-n @ 1 - 8 * ct-cstack + @
    dup 0x4000000000000000 band if
        0x3fffffffffffffff band dup if
            40 * ct-locs + dup 24 + @ swap 32 + @ tb-append
        else
            drop "?" tb-append
        end
    else
        dup @ swap 8 + @ tb-append
    end
end

# kind payload --
word rpush
    ct-rp @ rot rot val!
    ct-rp @ for-count 0 !
    ct-rp ct-rp @ 16 + !
end

# addr -- addr': the cell of for-counts for the return stack's cell at addr
word for-count
    ct-rstack - 2 /
    dup 0x50000 >= if
        "the compile-time return stack is too deep" fail-tok
    end
    for-counts +
end

word rpop
    ct-rp ct-rp @ 16 - !
    ct-rp @ val@
end

# ---- Text being made (ct-tb, as a stack: a part starts where the text is)

word tb-byte
    ct-tb ct-tb-n @ + swap c!
    ct-tb-n ct-tb-n @ 1 + !
end

# addr n --
word tb-append
    with a n in
        a @ ct-tb ct-tb-n @ + n @ copy-bytes
        ct-tb-n ct-tb-n @ n @ + !
    end
end

word tb-udec
    dup 9 > if
        dup 10 / tb-udec
    end
    10 % '0' + tb-byte
end

word tb-dec
    # (the most negative number has no positive one)
    dup 1 63 shl == if
        drop "-9223372036854775808" tb-append ret
    end
    dup 0 < if
        '-' tb-byte 0 swap -
    end
    tb-udec
end

# start -- rec: the text from start on, as a string record (the text is
# taken back)
word tb-take
    with s in
        ct-tb s @ + ct-tb-n @ s @ - ct-str
        ct-tb-n s @ !
    end
end

# kind payload --: the value's text: an integer in decimal, a string as
# it is, a token's lexeme, Syntax's text, a list's values with spaces
word ct-render
    with k v in
        k @ 0 == if
            v @ tb-dec ret
        end
        k @ 1 == k @ 4 == or if
            v @ str-text tb-append ret
        end
        k @ 3 == if
            v @ @ str-text tb-append ret
        end
        k @ 2 == if
            v @ @ for
                v @ @ r@ - v @ 16 + @ swap 16 * + val@ ct-render
                r@ 1 > if
                    32 tb-byte
                end
            end
            ret
        end
        k @ 7 == if
            ret
        end
        "compile-time code: this value has no text" fail-tok
    end
end

# kind payload -- addr n: the value's text, on the text being made (the
# caller takes it back)
word ct-text
    ct-tb-n @
    with k v s in
        k @ v @ ct-render
        ct-tb s @ + ct-tb-n @ s @ -
    end
end

# ---- Lists

# -- rec
word list-make
    24 ct-alloc
    dup 0 !
    dup 8 + 8 !
    dup 16 + 128 ct-alloc !
end

# list kind payload --
word list-push
    with l k v in
        l @ @ l @ 8 + @ == if
            l @ 8 + @ 32 * ct-alloc
            with nb in
                l @ 16 + @ nb @ l @ @ 16 * copy-bytes
                l @ 16 + nb @ !
                l @ 8 + l @ 8 + @ 2 * !
            end
        end
        l @ 16 + @ l @ @ 16 * + k @ v @ val!
        l @ l @ @ 1 + !
    end
end

# list i -- i': an index from the end when it is negative
word list-norm
    with l i in
        i @ 0 < if
            i @ l @ @ +
        else
            i @
        end
    end
end

# list i -- addr: value i's cells (i from the end when it is negative)
word list-at
    with l i in
        i l @ i @ list-norm !
        i @ 0 < i @ l @ @ >= or if
            "compile-time code: a list index out of range" fail-tok
        end
        l @ 16 + @ i @ 16 * +
    end
end

# ---- Tokens and Syntax

# -- payload: the parser's token as a token value: its lexeme's record,
# line, file and column, where its text is and its length (0: none), and
# its origin (0: from its text)
word tok-value
    56 ct-alloc
    dup tok @ tok-len @ ct-str !
    dup 8 + tok-line @ !
    dup 16 + file @ !
    dup 24 + tok-column !
    dup 32 + tok @ !
    dup 40 + tok-len @ !
end

# -- n: the token's column, in code points from 1
word tok-column tok @ col-of end

# addr -- column: of the byte at addr on its line (from 1, in code points)
word col-of
    0
    with p c in
        while c @ 4096 < if p @ 1 - c@ dup '\n' != swap 0 != and else 0 end do
            p p @ 1 - !
            p @ c@ 0xc0 band 0x80 != if
                c c @ 1 + !
            end
        end
        c @ 1 +
    end
end

# -- payload: a backtick token, where the parser's token is
word bt-value
    tok-value
    dup "`" ct-str !
end

# rec -- list: Syntax's tokens (its text read as the source is)
word syntax-tokens
    cur @ src-end @ lineno @ mfloor @ tok @ tok-len @ tok-line @ list-make
    with r oc oe ol omf ot otl otline l in
        cur r @ 8 + ! src-end r @ 8 + r @ @ + ! mfloor mdepth @ !
        begin
            token
            tok-len @ 0 == if
                break
            end
            # (a quotation is its backticks and its tokens, as in l2c)
            tok @ c@ '`' == tok-len @ 1 > and if
                l @ 3 bt-value list-push
                tok @ 1 + tok-len @ 2 - ct-str syntax-tokens
                0
                with inner i in
                    while i @ inner @ @ < do
                        l @ inner @ i @ list-at val@ list-push
                        i i @ 1 + !
                    end
                end
                l @ 3 bt-value list-push
                continue
            end
            l @ 3 tok-value list-push
        again
        cur oc @ ! src-end oe @ ! lineno ol @ ! mfloor omf @ !
        tok ot @ ! tok-len otl @ ! tok-line otline @ !
        l @
    end
end

# ---- Source cursors

# addr -- n: the length of the UTF-8 character there
word utf8-len
    c@
    with c in
        c @ 0xc0 < if
            1 ret
        end
        c @ 0xe0 < if
            2 ret
        end
        c @ 0xf0 < if
            3 ret
        end
        4
    end
end

# addr n -- count: the code points
word cp-count
    0
    with a n c in
        while n @ 0 > do
            a @ utf8-len n @ min
            with k in
                a a @ k @ + !
                n n @ k @ - !
                c c @ 1 + !
            end
        end
        c @
    end
end

# addr n i -- offset: where code point i starts
word cp-offset
    0
    with a n i off in
        i @ for
            off @ n @ < if
                off off @ a @ off @ + utf8-len + !
            end
        end
        off @ n @ min
    end
end

# cursor -- flag
word cursor-eof?
    dup 16 + @ swap @ @ >=
end

# cursor -- cp: the code point at the cursor
word cursor-cp
    dup cursor-eof? if
        "source-cursor: at the end of the source" fail-tok
    end
    dup @ 8 + swap 16 + @ + utf8-value
end

# ---- Compiling a body
#
# The operations (ct-run runs them):
#
#   1 N    push the integer N        9 I     push the address of local I
#   2 V    push the value at V       10 I    push the macro's argument I
#   3 E    call the word E           11 N    a quotation of N parts, the N
#   4 B    run the built-in B                operations after it (12 a
#   5 I    go to operation I                 string, 13 an argument, 14
#   6 I    pop; if false, go to I            the code at I, its value)
#   7      return                    15      the end of a part's code
#   8 B*65536+N: pop N values into   16 I    for: pop the count; none, go
#          locals B ... B+N-1                to I
#                                    17 I    for's next turn: go to I

# op arg --
word cg-op
    cg-base @ cg-n @ 16 * + rot rot val!
    cg-n cg-n @ 1 + !
end

# i target --: operation i goes to target
word cg-patch
    swap 16 * cg-base @ + 8 + swap !
end

# The tokens up to the one that ends them; which it was: 0 end, 1 else,
# 2 do, 3 again, 4 the input's end, 7 ;
word ct-seq
    cg-mtop @
    cg-mtop 0 !
    ct-seq-in
end

# mt -- ending: (a [ that starts a pattern ends a clause's body when mt:
# 8; => ends a guard: 9)
word ct-seq-in
    cgf-n @
    with mt sf in
        begin
            token
            tok-len @ 0 == if
                4 ret
            end
            rewrite? if
                continue
            end
            control-override? if
                continue
            end
            "=>" tok= if
                9 ret
            end
            mt @ "[" tok= and if
                match-header? if
                    8 ret
                end
            end
            "end" tok= if
                # (a frame compile-time code opened here is closed first)
                cgf-n @ sf @ > if
                    cgf-n cgf-n @ 1 - !
                    cgf-n @ 16 * cgf + @ frame-close
                    continue
                end
                0 ret
            end
            "else" tok= if
                1 ret
            end
            "do" tok= if
                2 ret
            end
            "again" tok= if
                3 ret
            end
            ";" tok= if
                7 ret
            end
            "if" tok= if
                # (an if on the line of an else continues its chain: one end
                # closes them)
                tok-line @ cg-else @ == if
                    cg-else -1 !
                    ct-if
                    0 ret
                end
                ct-if
                continue
            end
            ct-token
        again
    end
end

# ending wanted --
word ct-expect
    != if
        "unexpected token in compile-time code" fail-tok
    end
end

word ct-if
    cg-else @ cg-n @
    with old jz in
        6 0 cg-op
        cg-else -1 !
        ct-seq
        dup 1 == if
            drop
            cg-n @
            with jp in
                5 0 cg-op
                jz @ cg-n @ cg-patch
                cg-else tok-line @ !
                ct-seq 0 ct-expect
                jp @ cg-n @ cg-patch
            end
        else
            0 ct-expect
            jz @ cg-n @ cg-patch
        end
        cg-else old @ !
    end
end

# kind -- (a loop's state saved): the loop starts
word loop-enter
    cg-loop @ cg-cont @ cg-fixfloor @ cg-else @ cg-loopm @ cg-loopf @
    with k ol oc of oe om olf in
        cg-loop k @ !
        cg-fixfloor cg-nfix @ !
        cg-else -1 !
        cg-loopm cg-mdepth @ !
        cg-loopf cgf-n @ !
        ol @ oc @ of @ oe @ om @ olf @
    end
end

# (the state saved) --: its breaks go here, the loop ends
word loop-leave
    cg-loopf swap !
    cg-loopm swap !
    with ol oc of oe in
        cg-nfix @ cg-fixfloor @ - for
            cg-nfix @ r@ - 8 * cg-fixes + @ cg-n @ cg-patch
        end
        cg-nfix cg-fixfloor @ !
        cg-loop ol @ ! cg-cont oc @ ! cg-fixfloor of @ ! cg-else oe @ !
    end
end

word ct-while
    1 loop-enter
    cg-cont cg-n @ !
    ct-seq 2 ct-expect
    cg-n @
    with jz in
        6 0 cg-op
        ct-seq 0 ct-expect
        5 cg-cont @ cg-op
        jz @ cg-n @ cg-patch
    end
    loop-leave
end

word ct-begin
    1 loop-enter
    cg-cont cg-n @ !
    ct-seq 3 ct-expect
    5 cg-cont @ cg-op
    loop-leave
end

# for: pop the count (none: to its end), to the body; then each next
# turn, back to the body or out
word ct-for
    2 loop-enter
    cg-n @
    with fs in
        16 0 cg-op
        5 fs @ 4 + cg-op
        17 fs @ 4 + cg-op
        5 0 cg-op
        cg-cont fs @ 2 + !
        ct-seq 0 ct-expect
        5 fs @ 2 + cg-op
        fs @ cg-n @ cg-patch
        fs @ 3 + cg-n @ cg-patch
    end
    loop-leave
end

# id --: the number of a built-in
word ct-builtin-op
    dup tok @ tok-len @ ct-builtin-id == if
        loc-add 16 shl bor
    end
    4 swap cg-op
end

# addr -- index: the place of a byte of the token's text, kept (ct-locs)
word loc-at
    tok @ tok-line @
    with a p ln in
        while p @ a @ < do
            p @ c@ '\n' == if ln ln @ 1 + ! end
            p p @ 1 + !
        end
        ct-nlocs @ 0 == if
            ct-nlocs 1 !
        end
        ct-nlocs @ 40 * ct-locs +
        with l in
            l @ file @ ! l @ 8 + ln @ ! l @ 16 + a @ col-of !
            l @ 24 + a @ ! l @ 32 + 1 !
        end
        ct-nlocs @
        ct-nlocs ct-nlocs @ 1 + !
    end
end

# left loc --: a `$( ... )` that did not leave one value (left: the values
# it left), at its `)`
word splice-error
    40 * ct-locs +
    with left l in
        ct-tb-n @
        with s in
            "[syntax-splice-invalid] `$( " tb-append 0xe2 tb-byte 0x80 tb-byte 0xa6 tb-byte
            " )` must leave one value: it may consume at most one " tb-append
            "value and must push one (net change 0 or +1), got " tb-append
            left @ 0 >= if '+' tb-byte end
            left @ tb-dec
            dg-col l @ 16 + @ ! dg-len 1 ! dg-line l @ 8 + @ !
            s @ tb-take str-text 0 0 l @ @ l @ 8 + @ fail-at
        end
    end
end

# -- index: the token's place, kept (ct-locs)
word loc-add
    ct-nlocs @ 0 == if
        ct-nlocs 1 !
    end
    ct-nlocs @ 40 * ct-locs +
    with l in
        l @ file @ ! l @ 8 + tok-line @ ! l @ 16 + tok-column !
        l @ 24 + tok @ ! l @ 32 + tok-len @ !
    end
    ct-nlocs @
    ct-nlocs ct-nlocs @ 1 + !
end

word ct-break
    1 cg-frame-exit if
        ret
    end
    cg-loop @ 0 == if
        "break outside a loop" fail-tok
    end
    leave-matches
    cg-loop @ 2 == if
        15 ct-builtin-op
    end
    cg-nfix @ 8 * cg-fixes + cg-n @ !
    cg-nfix cg-nfix @ 1 + !
    5 0 cg-op
end

word ct-continue
    0 cg-frame-exit if
        ret
    end
    cg-loop @ 0 == if
        "continue outside a loop" fail-tok
    end
    leave-matches
    5 cg-cont @ cg-op
end

word ct-with
    cg-nloc @ cg-slot @ 0
    with onl os n in
        begin
            token
            tok-len @ 0 == if
                "with without in" fail
            end
            "in" tok= if
                break
            end
            cg-nloc @ 32 * cg-locs +
            dup tok @ !
            dup 8 + tok-len @ !
            16 + cg-slot @ n @ + !
            cg-nloc cg-nloc @ 1 + !
            n n @ 1 + !
        again
        8 os @ 65536 * n @ + cg-op
        cg-slot os @ n @ + !
        cg-slot @ cg-slots @ > if
            cg-slots cg-slot @ !
        end
        cg-else @
        cg-else -1 !
        ct-seq 0 ct-expect
        cg-else swap !
        cg-nloc onl @ ! cg-slot os @ !
    end
end

# -- slot: the token as a local of the body (-1: none)
word ct-find-local
    cg-nloc @
    begin
        1 -
        dup cg-locfloor @ < if
            drop -1 ret
        end
        dup 32 * cg-locs +
        dup @ swap 8 + @ tok @ tok-len @ s= if
            32 * cg-locs + 16 + @ ret
        end
    again
end

# addr n -- i: the macro parameter of that name (-1: none)
word ct-find-param
    with a n in
        cg-params @ 0 == if
            -1 ret
        end
        cg-params @ @ for
            cg-params @ @ r@ -
            with i in
                cg-params @ 8 + i @ 16 * + dup @ swap 8 + @ a @ n @ s= if
                    i @ ret
                end
            end
        end
        -1
    end
end

# value-kind payload --: an operation pushing a constant value
word ct-const-op
    16 ct-alloc
    with k v a in
        a @ k @ v @ val!
        2 a @ cg-op
    end
end

word ct-token
    tok @ c@ '"' == if
        1 decode-string ct-str ct-const-op ret
    end
    tok @ c@ '\'' == if
        1 char-value cg-op ret
    end
    tok @ c@ '`' == if
        ct-quote ret
    end
    ct-find-local dup -1 != if
        9 swap cg-op ret
    end
    drop
    tok @ c@ '$' == tok-len @ 1 > and cg-mdepth @ 0 > and if
        24 tok @ 1 + tok-len @ 1 - bind-ref cg-op ret
    end
    tok @ c@ '$' == tok-len @ 1 > and if
        tok @ 1 + tok-len @ 1 - ct-find-param dup -1 != if
            10 swap cg-op ret
        end
        drop
    end
    "while" tok= if ct-while ret end
    "for" tok= if ct-for ret end
    "begin" tok= if ct-begin ret end
    "with" tok= if ct-with ret end
    "break" tok= if ct-break ret end
    "continue" tok= if ct-continue ret end
    "ret" tok= if 7 0 cg-op ret end
    # (exit returns from the word in compile-time code, as in l2c)
    "exit" tok= if 7 0 cg-op ret end
    "CT" tok= if 1 1 cg-op ret end
    "match" tok= if
        ct-match ret
    end
    parse-number if
        1 swap cg-op ret
    end
    drop
    parse-float if
        1 swap cg-op ret
    end
    drop
    find-word dup 0 != if
        ct-word-ref ret
    end
    drop
    # (an operator's built-in stands for the program's definition of it, as
    # in l2c: without one there is none)
    tok @ tok-len @ ct-builtin-id dup 0 != tok @ tok-len @ bare-operator? not and if
        ct-builtin-op ret
    end
    drop
    # (found when it runs, as in l2c)
    26 tok @ tok-len @ ct-str cg-op
end

# addr n -- flag: an operator or return-stack word
word bare-operator?
    with a n in
        a @ n @ "+" s= a @ n @ "-" s= or a @ n @ "*" s= or a @ n @ "/" s= or a @ n @ "%" s= or
        a @ n @ "==" s= or a @ n @ "!=" s= or a @ n @ "<" s= or a @ n @ "<=" s= or a @ n @ ">" s= or
        a @ n @ ">=" s= or a @ n @ "not" s= or a @ n @ "pick" s= or a @ n @ ">r" s= or a @ n @ "r>" s= or
        a @ n @ "r@" s= or a @ n @ "rdrop" s= or a @ n @ "rpick" s= or a @ n @ "rswap" s= or
    end
end

# name --: a word compile-time code names, found as it runs
word ct-late
    dup str-text find-name
    with nm e in
        nm @ str-text ct-builtin-id
        with b in
            e @ 0 != if
                b @ if
                    b @ e @ prefer-def? not if
                        b @ ct-builtin ret
                    end
                end
                e @ 32 + @ 1 == if
                    tok @ tok-len @
                    with ot otl in
                        tok e @ 40 + @ ! tok-len e @ 48 + @ !
                        parse-number
                        tok ot @ ! tok-len otl @ !
                        if
                            cpush-int ret
                        end
                        drop
                    end
                end
                e @ 104 + @ 0 != e @ 32 + @ 5 != and e @ 120 + @ 0 != or e @ 32 + @ 7 == or if
                    e @ ct-call ret
                end
            end
            b @ 0 != nm @ str-text bare-operator? not and if
                b @ ct-builtin ret
            end
        end
        nm @ ct-unknown
    end
end

# entry --: a word named in compile-time code
word ct-word-ref
    with e in
        e @ 32 + @
        with kind in
            kind @ 1 == if
                tok e @ 40 + @ ! tok-len e @ 48 + @ !
                ct-token ret
            end
            kind @ 5 == if
                e @ expand-macro ret
            end
            # (the built-in of the name runs, unless the word's own
            # definition is preferred, as in l2c)
            e @ @ e @ 8 + @ ct-builtin-id dup 0 != if
                dup e @ prefer-def? not if
                    # (a definition of it may be preferred when it runs)
                    e @ 104 + @ 0 != e @ 112 + @ 3 band 0 == and over 115 != and if
                        dup tok @ tok-len @ ct-builtin-id == if
                            loc-add 16 shl bor
                        end
                        32 shl e @ bor 25 swap cg-op ret
                    end
                    ct-builtin-op ret
                end
            end
            drop
            kind @ 6 == if
                e @ 112 + @ 2 band if
                    e @ ct-expand-macro ret
                end
                e @ 112 + @ 1 band if
                    e @ 0 ct-invoke ret
                end
            end
        end
        3 e @
        e @ @ e @ 8 + @ tok @ tok-len @ s= if
            loc-add 32 shl bor
        end
        cg-op
    end
end

# id entry -- flag: the word's definition runs rather than the built-in id
# (as l2c chooses: emit is always the built-in; a definition in L2 runs when
# it is immediate, when it is an operator's (+, ==, pick, >r, ...), or when
# it is compile-only and not a stack, list or nil word)
word prefer-def?
    with b e in
        e @ 104 + @ 0 == b @ 115 == or if
            0 ret
        end
        e @ 112 + @ 9 band if
            1 ret
        end
        b @ 11 >= b @ 17 <= and b @ 20 >= b @ 30 <= and or b @ 33 == or if
            1 ret
        end
        e @ 112 + @ 4 band if
            b @ 10 <= b @ 70 >= b @ 89 <= and or b @ 99 == or b @ 120 == or b @ 121 == or
            b @ 130 >= b @ 141 <= and or not
            ret
        end
        0
    end
end

# kind value --: a part of the quotation being compiled
word seg-push
    cg-nsegs @ 16 * cg-segs + rot rot val!
    cg-nsegs cg-nsegs @ 1 + !
end

# start --: the quotation's text since start, a part of it
word seg-text
    dup ct-tb-n @ < if
        12 swap tb-take seg-push
    else
        drop
    end
end

# addr n -- n': the length of $( ... )'s code, up to its )
word splice-length
    1 0
    with a n depth i in
        while i @ n @ < do
            a @ i @ + c@
            with c in
                c @ '(' == if
                    depth depth @ 1 + !
                end
                c @ ')' == if
                    depth depth @ 1 - !
                    depth @ 0 == if
                        i @ ret
                    end
                end
                c @ '`' == if
                    i i @ 1 + !
                    while i @ n @ < if a @ i @ + c@ '`' != else 0 end do
                        a @ i @ + c@ '\\' == if
                            i i @ 1 + !
                        end
                        i i @ 1 + !
                    end
                end
                c @ '"' == if
                    i i @ 1 + !
                    while i @ n @ < if a @ i @ + c@ '"' != else 0 end do
                        a @ i @ + c@ '\\' == if
                            i i @ 1 + !
                        end
                        i i @ 1 + !
                    end
                end
            end
            i i @ 1 + !
        end
        "unterminated $( in a quotation" fail-tok
    end
end

# addr n --: compiled as code (of a quotation's $( ))
word ct-compile-text
    cur @ src-end @ lineno @ mfloor @ tok @ tok-len @ tok-line @
    with a n oc oe ol omf ot otl otline in
        cur a @ ! src-end a @ n @ + ! mfloor mdepth @ !
        ct-seq 4 ct-expect
        cur oc @ ! src-end oe @ ! lineno ol @ ! mfloor omf @ !
        tok ot @ ! tok-len otl @ ! tok-line otline @ !
    end
end

# c -- flag: a byte that ends a token in a quotation
word quote-sep?
    dup space? over single? or swap '`' == or
end

# p q0 -- flag: p starts a token of the quotation starting at q0
word starts-token?
    with p q0 in
        p @ q0 @ == if
            1 ret
        end
        p @ 1 - c@ quote-sep?
    end
end

# A quotation: its text, $NAME the argument of a macro's parameter (a
# token of its own), $( CODE ) the value CODE leaves, \` \$ \\ the
# character
word ct-quote
    tok @ 1 + tok-len @ 2 - cg-nsegs @ ct-tb-n @
    with p n sfloor ts in
        tok @ 1 +
        with q0 in
            begin
                n @ 0 <= if
                    break
                end
                p @ c@ '\\' == n @ 1 > and if
                    p @ 1 + c@
                    dup '`' == over '$' == or swap '\\' == or if
                        p p @ 1 + ! n n @ 1 - !
                    end
                    p @ c@ tb-byte
                    p p @ 1 + ! n n @ 1 - !
                    continue
                end
                p @ c@ '$' == n @ 1 > and if
                    p @ 1 + c@ '(' == if
                        ts @ seg-text
                        p @ 2 + n @ 2 - splice-length
                        dup p @ + 3 + over n @ swap - 3 - rep-suffix
                        dup 0 > if
                            with k sep mn len in
                                p @ 2 + k @ sep @ mn @ rep-seg
                                p p @ k @ + 3 + len @ + !
                                n n @ k @ - 3 - len @ - !
                            end
                            continue
                        end
                        drop drop drop
                        with k in
                            cg-n @
                            with jp in
                                5 0 cg-op
                                14 p @ 2 + k @ + loc-at 32 shl cg-n @ bor seg-push
                                p @ 2 + k @ ct-compile-text
                                15 0 cg-op
                                jp @ cg-n @ cg-patch
                            end
                            p p @ k @ + 3 + ! n n @ k @ - 3 - !
                        end
                        continue
                    end
                    p @ q0 @ starts-token? if
                        p @ 1 +
                        with s in
                            s @
                            while dup p @ n @ + < if dup c@ quote-sep? not else 0 end do
                                1 +
                            end
                            s @ -
                            with k in
                                ts @ seg-text
                                cg-mdepth @ 0 > if
                                    16 s @ k @ bind-ref seg-push
                                else
                                    s @ k @ ct-find-param
                                    dup -1 == if
                                        "unknown macro parameter" s @ k @ file @ tok-line @ fail-at
                                    end
                                    13 swap seg-push
                                end
                                p p @ k @ + 1 + ! n n @ k @ - 1 - !
                            end
                        end
                        continue
                    end
                end
                p @ c@ tb-byte
                p p @ 1 + ! n n @ 1 - !
            again
        end
        ts @ seg-text
        11 cg-nsegs @ sfloor @ - cg-op
        cg-nsegs @ sfloor @ - for
            cg-nsegs @ r@ - 16 * cg-segs + val@ cg-op
        end
        cg-nsegs sfloor @ !
    end
end

# c -- min: * 0, + 1, else -1
word star-char
    with c in
        c @ '*' == if
            0 ret
        end
        c @ '+' == if
            1 ret
        end
        -1
    end
end

# addr n -- sep min len: what follows a $( )'s ): a repetition's * or +,
# or a separator character and * or + (sep -1: none), the token ending
# there; len 0: not a repetition
word rep-suffix
    with a n in
        n @ 0 > if
            a @ c@ star-char
            dup 0 >= if
                n @ 1 == a @ 1 + c@ quote-sep? or if
                    -1 swap 1 ret
                end
            end
            drop
        end
        n @ 1 > if
            a @ c@ single? if
                a @ 1 + c@ star-char
                dup 0 >= if
                    n @ 2 == a @ 2 + c@ quote-sep? or if
                        a @ c@ swap 2 ret
                    end
                end
                drop
            end
        end
        -1 0 0
    end
end

# addr k sep min --: a part repeating the text of $( ) (addr k)
word rep-seg
    32 ct-alloc
    with a k sep mn r in
        a @ k @ rep-parts
        r @ 8 + swap !
        r @ swap !
        r @ 16 + sep @ !
        r @ 24 + mn @ !
        17 r @ seg-push
    end
end

# addr n -- segs count: a repetition's parts: text, $NAME, repetitions
word rep-parts
    cg-nsegs @ ct-tb-n @
    with p n sfloor ts in
        p @
        with q0 in
            begin
                n @ 0 <= if
                    break
                end
                p @ c@ '\\' == n @ 1 > and if
                    p @ 1 + c@
                    dup '`' == over '$' == or swap '\\' == or if
                        p p @ 1 + ! n n @ 1 - !
                    end
                    p @ c@ tb-byte
                    p p @ 1 + ! n n @ 1 - !
                    continue
                end
                p @ c@ '$' == n @ 1 > and if
                    p @ 1 + c@ '(' == if
                        p @ 2 + n @ 2 - splice-length
                        with k in
                            p @ k @ + 3 + n @ k @ - 3 - rep-suffix
                            with sep mn len in
                                len @ 0 == if
                                    "$( CODE ) cannot be in a $( ... )* repetition" fail-tok
                                end
                                ts @ seg-text
                                p @ 2 + k @ sep @ mn @ rep-seg
                                p p @ k @ + 3 + len @ + !
                                n n @ k @ - 3 - len @ - !
                            end
                        end
                        continue
                    end
                    p @ q0 @ starts-token? if
                        p @ 1 +
                        with s in
                            s @
                            while dup p @ n @ + < if dup c@ quote-sep? not else 0 end do
                                1 +
                            end
                            s @ -
                            with k in
                                ts @ seg-text
                                16 s @ k @ bind-ref seg-push
                                p p @ k @ + 1 + ! n n @ k @ - 1 - !
                            end
                        end
                        continue
                    end
                end
                p @ c@ tb-byte
                p p @ 1 + ! n n @ 1 - !
            again
        end
        ts @ seg-text
        cg-nsegs @ sfloor @ - 16 * ct-alloc
        with segs in
            cg-segs sfloor @ 16 * + segs @ cg-nsegs @ sfloor @ - 16 * copy-bytes
            segs @ cg-nsegs @ sfloor @ -
            cg-nsegs sfloor @ !
        end
    end
end

# segs n list --: the names the parts' $NAME use (in repetitions too)
word seg-names
    with segs n l in
        n @ for
            segs @ n @ r@ - 16 * + val@
            with sk sa in
                sk @ 16 == if
                    l @ 1 sa @ @ list-index 0 < if
                        l @ 1 sa @ @ list-push
                    end
                end
                sk @ 17 == if
                    sa @ @ sa @ 8 + @ l @ seg-names
                end
            end
        end
    end
end

# segs n --: the parts' text, on the text being made
word segs-render
    with segs n in
        n @ for
            segs @ n @ r@ - 16 * + val@
            with sk sa in
                sk @ 12 == if
                    sa @ str-text tb-append
                end
                sk @ 16 == if
                    sa @ splice-value ct-render
                end
                sk @ 17 == if
                    sa @ rep-render
                end
            end
        end
    end
end

# rec -- kind payload: a $NAME's value, spliced (a repetition group's
# binding only in a $( )* of its own)
word splice-value
    dup bind-value
    with r k v in
        k @ 2 == r @ @ str-text 0 bind-find 0 != and if
            ct-tb-n @
            with s in
                "[syntax-splice-invalid] '$" tb-append r @ @ str-text tb-append
                "' is repeated (bound by a $( )* group); splice it inside $( ... )*" tb-append
                s @ tb-take str-text rw-error
            end
        end
        k @ v @
    end
end

# rec --: a repetition's text: its parts once per value of the names
# bound to lists it uses, the separator between
word rep-render
    list-make list-make -1 0
    with r names reps count i in
        r @ @ r @ 8 + @ names @ seg-names
        while i @ names @ @ < do
            names @ i @ list-at 8 + @
            dup str-text 0 bind-find
            dup 0 != if
                dup 8 + @ 2 == if
                    16 + @
                    count @ -1 == if
                        count over @ !
                    end
                    dup @ count @ != if
                        "$( ... )* repeats bindings of different lengths" fail-tok
                    end
                    reps @ rot rot list-push
                else
                    drop drop
                end
            else
                drop drop
            end
            i i @ 1 + !
        end
        reps @ @ 0 == if
            "$( ... )* repeats nothing: it uses no binding of a repetition group" fail-tok
        end
        count @ r @ 24 + @ < if
            "$( ... )+ needs at least one repetition" fail-tok
        end
        0
        with k in
            while k @ count @ < do
                k @ 0 > if
                    32 tb-byte
                    r @ 16 + @ 0 >= if
                        r @ 16 + @ tb-byte 32 tb-byte
                    end
                end
                ct-bind-n @ 0
                with obn j in
                    while j @ reps @ @ < do
                        reps @ j @ list-at val@
                        k @ list-at val@ bind-push
                        j j @ 1 + !
                    end
                    r @ @ r @ 8 + @ segs-render
                    ct-bind-n obn @ !
                end
                k k @ 1 + !
            end
        end
    end
end

# rec -- code: the body compiled (once): its frame's cells, its number of
# operations, the operations
word ct-code
    with r in
        r @ 32 + @ 0 == if
            r @ 32 + r @ ct-compile !
        end
        r @ 32 + @
    end
end

# rec -- code: a body compiled (see ct-compile-body), with the control
# frames and labels of compile-time code in it its own
word ct-compile
    ct-target @ cgf-floor @ cg-loopf @ cg-labfloor @ cg-lfixfloor @ rw-off @
    with r ot ocf olf olb olx orw in
        r @ rw-for-record
        ct-target 1 !
        cgf-floor cgf-n @ ! cg-loopf cgf-n @ !
        cg-labfloor cg-nlab @ ! cg-lfixfloor cg-nlfix @ !
        r @ ct-compile-body
        cgf-n @ cgf-floor @ > if
            "a block compile-time code opened is not closed" fail-tok
        end
        dup cg-resolve
        cg-nlab cg-labfloor @ ! cg-nlfix cg-lfixfloor @ !
        ct-target ot @ ! cgf-floor ocf @ ! cg-loopf olf @ !
        cg-labfloor olb @ ! cg-lfixfloor olx @ ! rw-off orw @ !
    end
end

word ct-compile-body
    cur @ src-end @ lineno @ file @ mfloor @ tok @ tok-len @ tok-line @
    cg-base @ cg-n @ cg-locfloor @ cg-slots @ cg-slot @ cg-params @ cg-else @
    cg-loop @ cg-cont @ cg-fixfloor @ cg-mdepth @ cg-loopm @ cg-mtop @
    with r oc oe ol of omf ot otl otline ob ocn olf osl osn opa oel olp oct off omd olm omt in
        cg-mdepth 0 ! cg-loopm 0 ! cg-mtop 0 !
        cg-base cg-base @ cg-n @ 16 * + ! cg-n 0 !
        cg-locfloor cg-nloc @ ! cg-slots 0 ! cg-slot 0 !
        cg-params r @ 40 + @ ! cg-else -1 ! cg-loop 0 !
        cur r @ @ ! src-end r @ 8 + @ ! lineno r @ 16 + @ ! file r @ 24 + @ !
        mfloor mdepth @ !
        ct-seq r @ 48 + @ ct-expect
        7 0 cg-op
        cg-n @ 16 * 16 + ct-alloc
        dup cg-slots @ !
        dup 8 + cg-n @ !
        cg-base @ over 16 + cg-n @ 16 * copy-bytes
        cur oc @ ! src-end oe @ ! lineno ol @ ! file of @ ! mfloor omf @ !
        tok ot @ ! tok-len otl @ ! tok-line otline @ !
        cg-base ob @ ! cg-n ocn @ ! cg-locfloor olf @ ! cg-slots osl @ ! cg-slot osn @ !
        cg-params opa @ ! cg-else oel @ ! cg-loop olp @ ! cg-cont oct @ ! cg-fixfloor off @ !
        cg-mdepth omd @ ! cg-loopm olm @ ! cg-mtop omt @ !
    end
end

# ---- match in compile-time code
#
# A match tests the input that follows: the first clause whose pattern
# fits the next values (a token, or a quotation as Syntax) takes them, and
# its $NAME bindings are in force in its body.  A pattern is a record of
# elements, 56 bytes each: its kind (0 a token, 1 *, 2 a binding, 3 a
# repetition group, 4 a range), the token's text or the binding's name, a
# binding's constraint (0 none, 1 any, 2 ident, 3 int, 4 float, 5 number,
# 6 string, 7 char, 8 literal, 9 syntax), a range's ends or a group's
# elements and their number, a group's separator and its least count.  A
# clause is its alternatives' number, their (elements, number) pairs and
# the operation its failure goes to.

inline word ct-bind-n 0x20000300 end    # the bindings in force,
inline word ct-save-n 0x20000308 end    # the clauses entered,
inline word mi-n 0x20000310 end         # the values the match read and
inline word mi-done 0x20000318 end      # whether the input ended there,
inline word mt-floor 0x20000320 end     # the first binding the pattern sees,
inline word cg-mdepth 0x20000328 end    # the matches the body being
inline word cg-loopm 0x20000330 end     # compiled is in (at its innermost
inline word cg-mtop 0x20000338 end      # loop), whether a [ may start a
inline word cg-npat 0x20000340 end      # clause, a pattern's tokens
inline word in-rword 0x20000348 end     # a word's body is compiled into
inline word ct-taint 0x20000350 end     # the program; it uses a
inline word taint-name 0x20000358 end   # compile-only word (the first:
inline word taint-len 0x20000360 end    # its name, file and line)
inline word taint-file 0x20000368 end
inline word taint-line 0x20000370 end
inline word taint-col 0x20000910 end
inline word lexscan 0x20000918 end      # the file read ahead for its strings
inline word ct-cstack 0x5fb00000 end    # the compile-time words running (entries)
inline word rec-term 0x20000920 end     # the retry limit a recovery reached (0: none)
inline word ct-locs 0x5fc00000 end      # places of built-ins' calls in compiled
                                        # compile-time code: file, line,
                                        # column, name, length (40 bytes)
inline word ct-nlocs 0x20000928 end
inline word ct-op-loc 0x20000930 end    # the built-in running: its place (0: none)
inline word ct-cfloor 0x20000938 end    # the words of ct-cstack the stack note shows
                                        # from (handlers run on their own)
inline word pend-n 0x20000940 end       # an error being dispatched to handlers,
inline word pend-term 0x20000948 end    # as printed (pend-buf), and whether
inline word pend-buf 0x5d200000 end     # the dispatch is terminal
inline word cs-n 0x20000968 end         # frames in ct-cstack: a word's entry, or a
                                        # built-in's place (with bit 62)
inline word rec-done 0x20000950 end      # the error was dispatched to handlers
inline word bi-depth 0x20000970 end      # the stack's depth as the built-in running began
inline word dg-nostack 0x20000978 end     # no compile-time stack note for the next error
inline word dg-xa 0x20000980 end        # a note after the context's for the next error (text, length)
inline word dg-xn 0x20000988 end
inline word pr-tok 0x20000990 end       # the last priority directive (token, length, line, file)
inline word pr-len 0x20000998 end
inline word pr-line 0x200009a0 end
inline word pr-file 0x200009a8 end
inline word dg-fa 0x200009b0 end        # the block note for the next error, when no block
inline word dg-fn 0x200009b8 end        # the parser has open is its (text, length)
inline word dg-pa 0x200009c0 end        # the next error's place is in this text, not
inline word dg-pn 0x200009c8 end        # a file: its name (alone, without notes)
inline word rec-f 0x20000958 end        # and its place (file, line; 0: the
inline word rec-ln 0x20000960 end       # token's)
inline word irecs 0x5fe00000 end        # each word's first recursive inline call (as a taint)
inline word wpos 0x5ff00000 end         # each depth's `with`: its line and column
inline word lstp 0x5ff08000 end         # each list literal open: its line and column
inline word taints 0x5fa00000 end       # each word's first compile-only word
                                        # (48 bytes): name, length, file,
                                        # line, column, whether it has one
inline word ct-pend-n 0x20000378 end    # definitions compile-time code made,
inline word ct-pend 0x56000000 end      # read at the next top-level form

inline word ct-binds 0x51300000 end     # name, kind, payload (32 bytes)
inline word ct-saves 0x51400000 end     # the bindings before, the input's
                                        # state after (64 bytes)
inline word ct-mi 0x51500000 end        # a value, the input's state after
                                        # it (80 bytes)
inline word cg-pat 0x51600000 end       # address, length

# addr --: the input's state (7 cells)
word lex-save
    with m in
        m @ cur @ ! m @ 8 + src-end @ ! m @ 16 + lineno @ ! m @ 24 + mdepth @ !
        m @ 32 + tok @ ! m @ 40 + tok-len @ ! m @ 48 + tok-line @ !
    end
end

word lex-load
    with m in
        cur m @ @ ! src-end m @ 8 + @ ! lineno m @ 16 + @ ! mdepth m @ 24 + @ !
        tok m @ 32 + @ ! tok-len m @ 40 + @ ! tok-line m @ 48 + @ !
    end
end

# -- addr: a clause entered
word save-push
    ct-save-n @ 64 * ct-saves +
    ct-save-n ct-save-n @ 1 + !
end

word save-top ct-save-n @ 1 - 64 * ct-saves + end

# --: the innermost clause left, its bindings gone
word m-leave
    ct-save-n @ 0 > if
        ct-bind-n save-top @ !
        ct-save-n ct-save-n @ 1 - !
    end
end

# name-rec kind payload --
word bind-push
    ct-bind-n @ 32 * ct-binds +
    with r k v e in
        e @ r @ !
        e @ 8 + k @ v @ val!
    end
    ct-bind-n ct-bind-n @ 1 + !
end

# addr n floor -- entry: the newest binding of the name from floor on (0:
# none)
word bind-find
    with a n fl in
        ct-bind-n @
        begin
            1 -
            dup fl @ < if
                drop 0 ret
            end
            dup 32 * ct-binds +
            dup @ str-text a @ n @ s= if
                nip ret
            end
            drop
        again
    end
end

# addr n -- rec: $NAME in code: the name and its macro parameter (-1: none)
word bind-ref
    16 ct-alloc
    with a n r in
        r @ a @ n @ ct-str !
        r @ 8 + a @ n @ ct-find-param !
        r @
    end
end

# rec -- kind payload: the binding's value, else the macro's argument
word bind-value
    with r in
        r @ @ str-text 0 bind-find
        dup 0 != if
            8 + val@ ret
        end
        drop
        r @ 8 + @ dup 0 >= if
            16 * ct-args @ + val@ ret
        end
        drop
        "compile-time code: an unbound name" r @ @ str-text file @ tok-line @ fail-at
    end
end

# addr n -- rec: a quotation's text, \` \\ \$ read as the character
word quote-text
    ct-tb-n @
    with a n s in
        while n @ 0 > do
            a @ c@ '\\' == n @ 1 > and if
                a @ 1 + c@
                dup '`' == over '\\' == or swap '$' == or if
                    a a @ 1 + ! n n @ 1 - !
                end
            end
            a @ c@ tb-byte
            a a @ 1 + ! n n @ 1 - !
        end
        s @ tb-take
    end
end

# --: the next input value read
word mi-read
    token
    tok-len @ 0 == if
        mi-done 1 ! ret
    end
    mi-n @ 80 * ct-mi +
    with m in
        tok @ c@ '`' == if
            m @ 4 tok @ 1 + tok-len @ 2 - quote-text val!
        else
            m @ 3 tok-value val!
        end
        m @ 16 + lex-save
    end
    mi-n mi-n @ 1 + !
end

# i -- kind payload flag: input value i
word mi-get
    with i in
        while i @ mi-n @ >= mi-done @ not and do
            mi-read
        end
        i @ mi-n @ < if
            i @ 80 * ct-mi + val@ 1
        else
            0 0 0
        end
    end
end

# addr n -- value flag: the text as an integer literal
word text-int
    tok @ tok-len @
    with a n ot otl in
        tok a @ ! tok-len n @ !
        parse-number
        tok ot @ ! tok-len otl @ !
    end
end

word text-float
    tok @ tok-len @
    with a n ot otl in
        tok a @ ! tok-len n @ !
        parse-float
        tok ot @ ! tok-len otl @ !
    end
end

# addr n -- flag
word ident-text?
    with a n in
        n @ 0 == if
            0 ret
        end
        a @ c@ digit-value 10 < if
            0 ret
        end
        n @ for
            a @ n @ + r@ - c@
            with c in
                c @ alnum? c @ '_' == or c @ 0x80 >= or not if
                    0 ret
                end
            end
        end
        1
    end
end

# addr n c -- flag: the lexeme is of constraint c (2 to 8)
word lexeme-kind?
    with a n c in
        c @ 2 == if
            a @ n @ ident-text? ret
        end
        a @ n @ text-int nip
        a @ n @ text-float nip over not and
        n @ 2 >= if
            a @ c@ '"' == a @ n @ + 1 - c@ '"' == and
        else
            0
        end
        n @ 3 >= if
            a @ c@ '\'' == a @ n @ + 1 - c@ '\'' == and
        else
            0
        end
        with int flt str chr in
            c @
            match
                [3] => int @
                [4] => flt @
                [5] => int @ flt @ or
                [6] => str @
                [7] => chr @
                [_] => int @ flt @ or str @ or chr @ or
            end
        end
    end
end

# kind payload c -- flag
word fits-constraint?
    with k v c in
        c @ 2 < if
            1 ret
        end
        c @ 9 == if
            k @ 4 == ret
        end
        k @ 3 != if
            0 ret
        end
        v @ @ str-text c @ lexeme-kind?
    end
end

# addr n el -- flag: an integer in the range
word range-fits?
    with a n el in
        a @ n @ text-int not if
            drop 0 ret
        end
        dup el @ 24 + @ >= swap el @ 32 + @ <= and
    end
end

# kind payload el -- flag: the value fits a token, * or a range
word elem-fits?
    with k v el in
        el @ @ 1 == if
            1 ret
        end
        k @ 3 != if
            0 ret
        end
        el @ @ 0 == if
            v @ @ str-text el @ 8 + @ str-text s= ret
        end
        v @ @ str-text el @ range-fits?
    end
end

# elems n ei vi -- end flag: elements ei on fit the input from value vi;
# their bindings are pushed (none when they do not fit)
word match-seq
    with es n ei vi in
        ei @ n @ == if
            vi @ 1 ret
        end
        es @ ei @ 56 * +
        with el in
            el @ @ 3 == if
                es @ n @ ei @ vi @ el @ match-group ret
            end
            vi @ mi-get
            with vk vp ok in
                ok @ not if
                    0 0 ret
                end
                el @ @ 2 == if
                    es @ n @ ei @ vi @ el @ vk @ vp @ match-capture ret
                end
                vk @ vp @ el @ elem-fits? not if
                    0 0 ret
                end
                es @ n @ ei @ 1 + vi @ 1 + match-seq
            end
        end
    end
end

word match-capture
    with es n ei vi el vk vp in
        vk @ vp @ el @ 16 + @ fits-constraint? not if
            0 0 ret
        end
        el @ 8 + @ str-text mt-floor @ bind-find
        dup 0 != if
            8 + val@ vk @ vp @ val-eq? not if
                0 0 ret
            end
            es @ n @ ei @ 1 + vi @ 1 + match-seq ret
        end
        drop
        ct-bind-n @
        with obn in
            el @ 8 + @ vk @ vp @ bind-push
            es @ n @ ei @ 1 + vi @ 1 + match-seq
            dup not if
                ct-bind-n obn @ !
            end
        end
    end
end

# el start sep? -- end flag: one turn of a group (after its separator when
# sep?), its bindings pushed, seeing none before; no values is no turn
word group-turn
    with el start sep in
        sep @ el @ 40 + @ 0 != and if
            start @ mi-get
            with sk sp ok in
                ok @ sk @ 3 == and not if
                    0 0 ret
                end
                sp @ @ str-text el @ 40 + @ str-text s= not if
                    0 0 ret
                end
            end
            start start @ 1 + !
        end
        mt-floor @
        with of in
            mt-floor ct-bind-n @ !
            el @ 24 + @ el @ 32 + @ 0 start @ match-seq
            mt-floor of @ !
            with iend ok in
                iend @ ok @ iend @ start @ != and
            end
        end
    end
end

# obn -- block: the bindings from obn on: their number, then each
word binds-block
    with obn in
        ct-bind-n @ obn @ -
        dup 32 * 8 + ct-alloc
        with k b in
            b @ k @ !
            obn @ 32 * ct-binds + b @ 8 + k @ 32 * copy-bytes
            b @
        end
    end
end

# list elems n --: the names the elements bind, once each
word names-into
    0
    with l es n i in
        while i @ n @ < do
            es @ i @ 56 * +
            with el in
                el @ @ 2 == if
                    l @ 1 el @ 8 + @ list-index 0 < if
                        l @ 1 el @ 8 + @ list-push
                    end
                end
                el @ @ 3 == if
                    l @ el @ 24 + @ el @ 32 + @ names-into
                end
            end
            i i @ 1 + !
        end
    end
end

# names -- flag: one of them is bound already
word names-clash?
    0
    with l i in
        while i @ l @ @ < do
            l @ i @ list-at 8 + @ str-text mt-floor @ bind-find if
                1 ret
            end
            i i @ 1 + !
        end
        0
    end
end

# block name-rec -- kind payload: the name's value in a group's turn (nil:
# none)
word block-find
    with b nm in
        b @ @ for
            b @ 8 + b @ @ r@ - 32 * +
            dup @ str-text nm @ str-text s= if
                8 + val@ ret
            end
            drop
        end
        7 0
    end
end

# names turns count --: each name bound to the list of its values in the
# first count turns
word bind-lists
    0
    with names its count k in
        while k @ names @ @ < do
            names @ k @ list-at 8 + @ list-make 0
            with nm l it in
                while it @ count @ < do
                    l @ its @ it @ list-at 8 + @ nm @ block-find list-push
                    it it @ 1 + !
                end
                nm @ 2 l @ bind-push
            end
            k k @ 1 + !
        end
    end
end

# elems n ei vi el -- end flag: a repetition group, as many turns as fit,
# then fewer while the rest of the pattern does not fit
word match-group
    with es n ei vi el in
        list-make vi @
        with its pos in
            begin
                ct-bind-n @
                with obn in
                    el @ pos @ its @ @ 0 > group-turn
                    with iend ok in
                        ok @ if
                            its @ iend @ obn @ binds-block list-push
                            pos iend @ !
                        end
                        ct-bind-n obn @ !
                        ok @
                    end
                end
                not if
                    break
                end
            again
            list-make dup el @ 24 + @ el @ 32 + @ names-into
            its @ @
            with names count in
                begin
                    count @ el @ 48 + @ < if
                        0 0 ret
                    end
                    names @ names-clash? if
                        0 0 ret
                    end
                    ct-bind-n @
                    with obn in
                        names @ its @ count @ bind-lists
                        count @ 0 == if
                            vi @
                        else
                            its @ count @ 1 - list-at @
                        end
                        with after in
                            es @ n @ ei @ 1 + after @ match-seq
                            with e2 ok2 in
                                ok2 @ if
                                    e2 @ 1 ret
                                end
                            end
                        end
                        ct-bind-n obn @ !
                    end
                    count count @ 1 - !
                again
            end
        end
    end
end

# rec -- flag: a clause's pattern tried on the input, which stays where it
# is; when it fits, the clause is entered: its bindings pushed, the input's
# state after its values kept
word m-try
    flush-direct
    ct-bind-n @ mt-floor @ 0 0 0 ct-save-n @ 64 * ct-saves +
    with r obn of ok fin i slot in
        slot @ 8 + lex-save
        mi-n 0 ! mi-done 0 !
        while ok @ not i @ r @ @ < and do
            ct-bind-n obn @ ! mt-floor obn @ !
            r @ 8 + @ i @ 16 * + val@ 0 0 match-seq
            ok swap ! fin swap !
            i i @ 1 + !
        end
        mt-floor of @ !
        slot @ 8 + lex-load
        ok @ not if
            ct-bind-n obn @ !
            0 ret
        end
        slot @ obn @ !
        fin @ 0 > if
            fin @ 1 - 80 * ct-mi + 16 + slot @ 8 + 56 copy-bytes
        end
        ct-save-n ct-save-n @ 1 + !
        1
    end
end

# --: [_]'s clause entered
word m-default
    save-push
    dup ct-bind-n @ !
    8 + lex-save
end

word m-fail
    flush-direct
    ct-tb-n @ 0 64 ct-alloc
    with s k ls in
        # (the input read is put back: recovery goes on from where it was)
        ls @ lex-save
        "[match-no-clause] no match clause fits the input (" tb-append
        while k @ 4 < do
            token
            tok-len @ 0 == if
                break
            end
            k @ if " " tb-append end
            tok @ c@ '`' == if "`...`" else tok @ tok-len @ end tb-append
            k k @ 1 + !
        end
        k @ 0 == if "end of input" tb-append end
        ") and there is no '[_]' default" tb-append
        ls @ lex-load
        s @ tb-take str-text fail
    end
end

# ---- Compiling a match

# i --: the token into the pattern's tokens
word pat-put
    16 * cg-pat +
    dup tok @ !
    8 + tok-len @ !
end

# i -- addr n
word pat-tok 16 * cg-pat + dup @ swap 8 + @ end

# i j -- flag: token j starts where token i ends
word adjacent?
    swap pat-tok + swap pat-tok drop ==
end

# addr n -- min: * 0, + 1, else -1
word star-plus?
    with a n in
        a @ n @ "*" s= if
            0 ret
        end
        a @ n @ "+" s= if
            1 ret
        end
        -1
    end
end

# addr n -- id (0: unknown)
word constraint-id
    with a n in
        a @ n @ "any" s= if 1 ret end
        a @ n @ "ident" s= if 2 ret end
        a @ n @ "int" s= if 3 ret end
        a @ n @ "float" s= if 4 ret end
        a @ n @ "number" s= if 5 ret end
        a @ n @ "string" s= if 6 ret end
        a @ n @ "char" s= if 7 ret end
        a @ n @ "literal" s= if 8 ret end
        a @ n @ "syntax" s= if 9 ret end
        0
    end
end

# el kind text-rec --
word elem-set
    with el k r in
        el @ k @ !
        el @ 8 + r @ !
        el @ 16 + 0 !
        el @ 40 + 0 !
    end
end

# addr n -- value flag: one end of lo..hi (hex with 0x, else decimal)
word range-end
    0 0 10
    with a n neg v base in
        n @ 0 > if
            a @ c@ '-' == if
                neg 1 ! a a @ 1 + ! n n @ 1 - !
            end
        end
        n @ 2 > if
            a @ c@ '0' == a @ 1 + c@ 32 bor 'x' == and if
                base 16 ! a a @ 2 + ! n n @ 2 - !
            end
        end
        n @ 0 == if
            0 0 ret
        end
        n @ for
            a @ c@ digit-value
            dup base @ >= if
                drop 0 0 ret
            end
            v v @ base @ * rot + !
            a a @ 1 + !
        end
        neg @ if
            0 v @ -
        else
            v @
        end
        1
    end
end

# addr n el -- flag: lo..hi, el made of it
word parse-range
    0 -1
    with a n el i d in
        while i @ 1 + n @ < do
            a @ i @ + c@ '.' == a @ i @ + 1 + c@ '.' == and if
                d @ 0 >= if
                    0 ret
                end
                d i @ !
                i i @ 1 + !
            end
            i i @ 1 + !
        end
        d @ 0 <= if
            0 ret
        end
        d @ 2 + n @ >= if
            0 ret
        end
        a @ d @ range-end not if
            drop 0 ret
        end
        a @ d @ + 2 + n @ d @ - 2 - range-end not if
            drop drop 0 ret
        end
        with lo hi in
            lo @ hi @ > if
                "an empty range (its start is past its end)" fail-tok
            end
            el @ 4 0 elem-set
            el @ 24 + lo @ !
            el @ 32 + hi @ !
            1
        end
    end
end

# el addr n --: $NAME or $NAME:CONSTRAINT (without the $)
word parse-capture
    0
    with el a n c in
        n @ for
            a @ n @ + r@ - c@ ':' == c @ 0 == and if
                c a @ n @ + r@ - !
            end
        end
        c @ 0 == if
            el @ 2 a @ n @ ct-str elem-set
        else
            el @ 2 a @ c @ a @ - ct-str elem-set
            c @ 1 + a @ n @ + c @ - 1 - constraint-id
            dup 0 == if
                "an unknown constraint (any, ident, int, float, number, string, char, literal, syntax)"
                fail-tok
            end
            el @ 16 + swap !
        end
        el @ 8 + @ @ 0 == if
            "a binding without a name" fail-tok
        end
    end
end

# first last el --: a group's elements
word group-inner
    with first last el in
        first @ last @ parse-elems
        el @ 32 + swap !
        el @ 24 + swap !
    end
end

# i last el -- i' (0: not a group): $( ... )* or $( ... )+, a separator
# between the ) and the * or +
word parse-group
    with i last el in
        i @ 1 + 0
        with c depth in
            while c @ last @ < do
                c @ pat-tok "(" s= if
                    depth depth @ 1 + !
                end
                c @ pat-tok ")" s= if
                    depth depth @ 1 - !
                    depth @ 0 == if
                        break
                    end
                end
                c c @ 1 + !
            end
            c @ 1 + last @ >= if
                0 ret
            end
            c @ c @ 1 + adjacent? not if
                0 ret
            end
            c @ 1 + pat-tok star-plus? dup 0 >= if
                el @ 3 0 elem-set
                el @ 48 + swap !
                i @ 2 + c @ el @ group-inner
                c @ 2 + ret
            end
            drop
            c @ 2 + last @ < if
                c @ 1 + c @ 2 + adjacent? if
                    c @ 2 + pat-tok star-plus? dup 0 >= if
                        el @ 3 0 elem-set
                        el @ 48 + swap !
                        el @ 40 + c @ 1 + pat-tok ct-str !
                        i @ 2 + c @ el @ group-inner
                        c @ 3 + ret
                    end
                    drop
                end
            end
            0
        end
    end
end

# i last el -- i': the element at token i
word parse-elem
    with i last el in
        i @ 1 + last @ < if
            i @ pat-tok "$" s= i @ 1 + pat-tok "(" s= and if
                i @ i @ 1 + adjacent? if
                    i @ last @ el @ parse-group dup 0 > if
                        ret
                    end
                    drop
                end
            end
        end
        i @ pat-tok
        with a n in
            a @ n @ "\\" s= if
                i @ 1 + last @ >= if
                    "a trailing \\ escapes nothing" fail-tok
                end
                el @ 0 i @ 1 + pat-tok ct-str elem-set
                i @ 2 + ret
            end
            a @ c@ '\\' == if
                el @ 0 a @ 1 + n @ 1 - ct-str elem-set
                i @ 1 + ret
            end
            a @ n @ "*" s= if
                el @ 1 0 elem-set
                i @ 1 + ret
            end
            a @ n @ el @ parse-range if
                i @ 1 + ret
            end
            a @ c@ '$' == n @ 1 > and if
                el @ a @ 1 + n @ 1 - parse-capture
                i @ 1 + ret
            end
            el @ 0 a @ n @ ct-str elem-set
            i @ 1 +
        end
    end
end

# first last -- elems n: the elements of tokens first .. last-1, separated
# by commas
word parse-elems
    over over swap - 56 * 56 + ct-alloc 0 1
    with i last es cnt expect in
        while i @ last @ < do
            expect @ not if
                i @ pat-tok "," s= not if
                    "expected , between pattern elements" fail-tok
                end
                expect 1 !
                i i @ 1 + !
                continue
            end
            i @ pat-tok "," s= if
                "an empty pattern element" fail-tok
            end
            i i @ last @ es @ cnt @ 56 * + parse-elem !
            cnt cnt @ 1 + !
            expect 0 !
        end
        cnt @ 0 == if
            "a pattern must match at least one value" fail-tok
        end
        expect @ if
            "a trailing , in a pattern" fail-tok
        end
        es @ cnt @
    end
end

# i k depth -- flag: an alternative ends at token i
word alt-end?
    with i k depth in
        i @ k @ == if
            1 ret
        end
        i @ pat-tok "|" s= depth @ 0 == and
    end
end

# k -- rec: a clause of the pattern's k tokens: its alternatives
word pattern-alts
    24 ct-alloc over 1 + 16 * ct-alloc 0 0 0
    with k r alts start depth i in
        r @ 0 !
        r @ 8 + alts @ !
        r @ 16 + -1 !
        while i @ k @ <= do
            i @ 1 + k @ < if
                i @ pat-tok "\\" s= if
                    i i @ 2 + !
                    continue
                end
                i @ pat-tok "$" s= i @ 1 + pat-tok "(" s= and if
                    i @ i @ 1 + adjacent? if
                        depth depth @ 1 + !
                    end
                end
            end
            i @ k @ < if
                i @ pat-tok drop c@ ')' == depth @ 0 > and if
                    depth depth @ 1 - !
                end
            end
            i @ k @ depth @ alt-end? if
                i @ start @ == if
                    "an empty alternative in a pattern" fail-tok
                end
                alts @ r @ @ 16 * + start @ i @ parse-elems val!
                r @ r @ @ 1 + !
                start i @ 1 + !
            end
            i i @ 1 + !
        end
        r @
    end
end

# -- rec: the pattern after a [, up to its ] (0: the default, [_])
word match-header
    0
    with k in
        begin
            token
            tok-len @ 0 == if
                "an unterminated pattern" fail
            end
            "]" tok= if
                break
            end
            "\\" tok= if
                k @ pat-put
                k k @ 1 + !
                token
                tok-len @ 0 == if
                    "an unterminated pattern" fail
                end
            end
            k @ pat-put
            k k @ 1 + !
        again
        k @ 0 == if
            "a pattern must match at least one value" fail-tok
        end
        k @ 1 == if
            0 pat-tok "_" s= if
                0 ret
            end
        end
        k @ pattern-alts
    end
end

# -- flag: the tokens after a [ are a clause's pattern (a ] that => or
# when follows)
word match-header?
    cur @ src-end @ lineno @ mdepth @ tok @ tok-len @ tok-line @ 0
    with c e l d t n tl r in
        begin
            token
            tok-len @ 0 == if
                break
            end
            "\\" tok= if
                token
                continue
            end
            "]" tok= if
                token
                "=>" tok= "when" tok= or r swap !
                break
            end
        again
        cur c @ ! src-end e @ ! lineno l @ ! mdepth d @ !
        tok t @ ! tok-len n @ ! tok-line tl @ !
        r @
    end
end

# A match: per clause, its pattern tried (18, to the next clause when it
# does not fit), its guard (19), the input taken (20), its body, the
# clause left (21) and on to the end; [_] entered (23); no clause fitting
# is an error (22)
word ct-match
    cg-mdepth cg-mdepth @ 1 + !
    loc-add
    token
    "[" tok= not if
        "a match without a clause" fail-tok
    end
    0 -1 0
    with ml prev chain dflt in
        begin
            dflt @ if
                "the default clause [_] must be the last" fail-tok
            end
            match-header
            with r in
                token
                prev @ if
                    prev @ 16 + cg-n @ !
                end
                prev r @ !
                r @ 0 == if
                    "=>" tok= not if
                        "expected => after [_]" fail-tok
                    end
                    dflt 1 !
                    23 0 cg-op
                else
                    "=>" tok= "when" tok= or not if
                        "expected => or when after a pattern" fail-tok
                    end
                    18 r @ cg-op
                    "when" tok= if
                        ct-seq 9 ct-expect
                        19 r @ cg-op
                    end
                    20 0 cg-op
                end
            end
            cg-mtop 1 !
            ct-seq
            21 0 cg-op
            cg-n @ 5 chain @ cg-op chain swap !
            dup 8 == if
                drop continue
            end
            0 ct-expect
            break
        again
        dflt @ not if
            prev @ 16 + cg-n @ !
            22 ml @ cg-op
        end
        chain @
        begin
            dup -1 == if
                drop break
            end
            dup 16 * cg-base @ + 8 + @
            swap cg-n @ cg-patch
        again
    end
    cg-mdepth cg-mdepth @ 1 - !
end

# --: as many clauses left as the innermost loop is in (a break or
# continue out of them)
word leave-matches
    cg-mdepth @ cg-loopm @ - for
        21 0 cg-op
    end
end

# ---- Control frames of compile-time code
#
# Compile-time code can open blocks of its own (stdlib/control.sl's if,
# for, while, ...).  A frame is a map: its "type", the labels it uses and
# "close_ops", the operations its end places (maps of "op" and "data").
# In a word's body a frame is a block on the control stack (ctl-fr holds
# it); in compile-time code being compiled, it is on cgf.  ct-target says
# which: 0 the program, 1 the code being compiled.  The operations are
# label, jump, branch_zero, for_begin, for_end, word and literal; a label
# is a name (in the program, its label; in compile-time code, a place
# found when the body is compiled).

# addr n -- flag: a control word a definition can replace
word override-name?
    with a n in
        a @ n @ "if" s= a @ n @ "else" s= or a @ n @ "for" s= or
        a @ n @ "while" s= or a @ n @ "do" s= or
    end
end

inline word ovr-told 0x200009d8 end     # the control words whose override was told (bits)

# --: the override of the token's control word told, the first time (as
# l2c tells it)
word override-notice
    0
    begin
        dup 5 == if break end
        dup "if   else for  whiledo   " drop swap 5 * + 5
        with i a n in
            while n @ 0 > if a @ n @ + 1 - c@ ' ' == else 0 end do n n @ 1 - ! end
            a @ n @ tok @ tok-len @ s= if
                ovr-told @ 1 i @ shl band if ret end
                ovr-told ovr-told @ 1 i @ shl bor !
                ct-tb-n @
                with s in
                    "[warn] default control structure (" tb-append a @ n @ tb-append
                    ") has been overridden; using custom implementation\n" tb-append
                    ct-tb s @ + ct-tb-n @ s @ - notice-out
                    ct-tb-n s @ !
                end
                ret
            end
            i @ 1 +
        end
    again
    drop
end

# -- flag: the token is a control word replaced by a definition (run here)
word control-override?
    tok @ tok-len @ override-name? not if
        0 ret
    end
    find-word
    dup 0 == if
        ret
    end
    with e in
        e @ 112 + @ 32 band 0 == if
            0 ret
        end
        e @ 112 + @ 1 band 0 == if
            "control override's handler is not immediate" fail-tok
        end
        override-notice
        e @ 0 ct-invoke
        1
    end
end

# map -- map': a copy (its keys and values lists new)
word map-copy
    16 ct-alloc
    with m c in
        c @ m @ @ list-copy !
        c @ 8 + m @ 8 + @ list-copy !
        c @
    end
end

# map addr n kind payload --: the map's string key set
word map-sput
    with m a n k v in
        m @ 1 a @ n @ ct-str k @ v @ map-put
    end
end

# map -- addr n: a frame's type ("" when it has none)
word frame-type
    "type" map-lookup drop
    with k v in
        k @ 1 == if
            v @ str-text ret
        end
        ""
    end
end

# map -- k: 1 a for loop's frame, 2 a while's or a begin's, 0 another's
word frame-loop-kind
    frame-type
    with a n in
        a @ n @ "for" s= if
            1 ret
        end
        a @ n @ "while" s= a @ n @ "begin" s= or if
            2 ret
        end
        0
    end
end

# addr n -- rec: a new label's name, L_<prefix>_<n>
word label-new
    ct-tb-n @
    with a n s in
        "L_" tb-append a @ n @ tb-append "_" tb-append new-label tb-dec
        s @ tb-take
    end
end

# list kind payload --: a value put first
word list-front
    with l k v in
        l @ k @ v @ list-push
        l @ @ 1 - 0 max
        with j in
            while j @ 0 > do
                l @ 16 + @ j @ 16 * + dup 16 - val@ val!
                j j @ 1 - !
            end
        end
        l @ 16 + @ k @ v @ val!
    end
end

# map -- list: the frame's close operations (a list made when it has none)
word close-ops
    with m in
        m @ "close_ops" map-lookup drop
        with k v in
            k @ 2 == if
                v @ ret
            end
            k @ 7 != if
                "control frame field 'close_ops' must be a list or nil" fail-tok
            end
            list-make
            with l in
                m @ "close_ops" 2 l @ map-sput
                l @
            end
        end
    end
end

# map isbreak kind -- addr n: where a break or continue of a loop frame
# goes: a for's label of its own (made the first time, placed by its end:
# a continue's before its next turn, a break's after it), a while's or a
# begin's end or begin
word frame-target
    with m isbreak fk in
        fk @ 1 == if
            m @ isbreak @ if "break" else "continue" end map-lookup drop
            with k v in
                k @ 1 == if
                    v @ str-text ret
                end
            end
            isbreak @ if "for_break" else "for_continue" end label-new
            with r in
                m @ isbreak @ if "break" else "continue" end 1 r @ map-sput
                map-make
                with d in
                    d @ "op" 1 "label" ct-str map-sput
                    d @ "data" 1 r @ map-sput
                    m @ close-ops
                    isbreak @ if
                        8 d @ list-push
                    else
                        8 d @ list-front
                    end
                end
                r @ str-text
            end
            ret
        end
        m @ isbreak @ if "end" else "begin" end map-lookup drop
        with k v in
            k @ 1 != if
                "break or continue: the loop frame has no label to jump to" fail-tok
            end
            v @ str-text
        end
    end
end

# rec kind --: an operation that cannot be made of the data
word op-kind-error
    ct-tb-n @
    with r k s in
        "[ct-argument-type] ct-op-emit: cannot build a '" tb-append r @ str-text tb-append "' op from a " tb-append
        k @ kind-text tb-append
        s @ tb-take str-text fail
    end
end

# kind payload -- la ln ea en: a for_begin's or for_end's labels
word loop-labels
    with k v in
        k @ 8 != if
            "ct-op-emit: a for_begin or for_end op's data is a map of loop and end" fail-tok
        end
        v @ "loop" map-lookup drop v @ "end" map-lookup drop
        with lk lv ek ev in
            lk @ 1 != ek @ 1 != or if
                "ct-op-emit: a for_begin or for_end op's data is a map of loop and end" fail-tok
            end
            lv @ str-text ev @ str-text
        end
    end
end

# rec kind payload --: an operation placed in the program
word asm-emit-op
    with r k v in
        r @ str-text
        with a n in
            a @ n @ "label" s= a @ n @ "jump" s= or a @ n @ "branch_zero" s= or if
                k @ 1 != if
                    r @ k @ op-kind-error
                end
                a @ n @ "label" s= if
                    v @ str-text type ":" say ret
                end
                a @ n @ "jump" s= if
                    "    jmp " type v @ str-text type nl ret
                end
                pop-rax
                "    test rax, rax" say
                "    jz " type v @ str-text type nl
                ret
            end
            a @ n @ "for_begin" s= a @ n @ "for_end" s= or if
                k @ v @ loop-labels
                with la ln ea en in
                    a @ n @ "for_begin" s= if
                        pop-rax
                        "    cmp rax, 0" say
                        "    jle " type ea @ en @ type nl
                        "    sub r13, 8" say
                        "    mov [r13], rax" say
                        la @ ln @ type ":" say
                        ret
                    end
                    "    mov rax, [r13]" say
                    "    dec rax" say
                    "    mov [r13], rax" say
                    "    jg " type la @ ln @ type nl
                    "    add r13, 8" say
                    ea @ en @ type ":" say
                end
                ret
            end
            a @ n @ "word" s= if
                k @ 1 != if
                    r @ k @ op-kind-error
                end
                v @ @ 0 == if
                    r @ k @ op-kind-error
                end
                tok @ tok-len @
                with sa sn in
                    tok v @ 8 + ! tok-len v @ @ !
                    # (a call of the word of that name: a macro or a
                    # compile-time word is not expanded or run)
                    find-word dup 0 != if
                        dup 32 + @ dup 5 == swap 6 == or if
                            drop 0
                        end
                    end
                    dup 0 != if
                        call-entry
                    else
                        drop
                        add-ref
                        "    call " type tok @ tok-len @ put-name nl
                    end
                    tok sa @ ! tok-len sn @ !
                end
                ret
            end
            a @ n @ "word_ptr" s= if
                k @ 1 != v @ @ 0 == or if
                    r @ k @ op-kind-error
                end
                tok @ tok-len @
                with sa sn in
                    # (as &NAME: word-pointer reads the name after its &)
                    tok v @ 7 + ! tok-len v @ @ 1 + !
                    word-pointer
                    tok sa @ ! tok-len sn @ !
                end
                ret
            end
            a @ n @ "literal" s= if
                k @ 0 == if
                    v @ push-value ret
                end
                k @ 1 == if
                    v @ str-text push-bytes ret
                end
                r @ k @ op-kind-error
            end
            "ct-op-emit: an op l2s does not take" a @ n @ file @ tok-line @ fail-at
        end
    end
end

# addr n -- i: the label of that name in the body being compiled
word cg-label
    with a n in
        cg-labfloor @
        with i in
            while i @ cg-nlab @ < do
                i @ 16 * cg-labs + @ str-text a @ n @ s= if
                    i @ ret
                end
                i i @ 1 + !
            end
        end
        cg-nlab @ 16 * cg-labs +
        dup a @ n @ ct-str !
        8 + -1 !
        cg-nlab @
        cg-nlab cg-nlab @ 1 + !
    end
end

# i --: the label is here
word cg-label-here
    16 * cg-labs + 8 +
    dup @ -1 != if
        "a label placed twice in compile-time code" fail-tok
    end
    cg-n @ !
end

# op i --: an operation going to label i (5 jump, 6 branch, 16 and 17 a
# for loop's)
word cg-jump-to
    with op li in
        cg-nlfix @ 16 * cg-lfix +
        dup cg-n @ !
        8 + li @ !
        cg-nlfix cg-nlfix @ 1 + !
        op @ 0 cg-op
    end
end

# code --: the operations going to labels pointed at them
word cg-resolve
    with c in
        cg-nlfix @ cg-lfixfloor @ - for
            cg-nlfix @ r@ - 16 * cg-lfix +
            with f in
                f @ 8 + @ 16 * cg-labs +
                with lb in
                    lb @ 8 + @ -1 == if
                        "a label compile-time code jumps to is not placed"
                        lb @ @ str-text file @ tok-line @ fail-at
                    end
                    c @ 16 + f @ @ 16 * + 8 + lb @ 8 + @ !
                end
            end
        end
    end
end

# rec kind payload --: an operation placed in the code being compiled
word cg-emit-op
    with r k v in
        r @ str-text
        with a n in
            a @ n @ "label" s= a @ n @ "jump" s= or a @ n @ "branch_zero" s= or if
                k @ 1 != if
                    r @ k @ op-kind-error
                end
                v @ str-text cg-label
                with li in
                    a @ n @ "label" s= if
                        li @ cg-label-here ret
                    end
                    a @ n @ "jump" s= if 5 else 6 end li @ cg-jump-to
                end
                ret
            end
            a @ n @ "for_begin" s= a @ n @ "for_end" s= or if
                k @ v @ loop-labels
                with la ln ea en in
                    a @ n @ "for_begin" s= if
                        16 ea @ en @ cg-label cg-jump-to
                        la @ ln @ cg-label cg-label-here
                        ret
                    end
                    17 la @ ln @ cg-label cg-jump-to
                    ea @ en @ cg-label cg-label-here
                end
                ret
            end
            a @ n @ "word" s= if
                k @ 1 != if
                    r @ k @ op-kind-error
                end
                v @ @ 0 == if
                    r @ k @ op-kind-error
                end
                tok @ tok-len @
                with sa sn in
                    tok v @ 8 + ! tok-len v @ @ !
                    find-word dup 0 != if
                        ct-word-ref
                    else
                        drop
                        tok @ tok-len @ ct-builtin-id dup 0 == if
                            "unknown word in compile-time code" fail-tok
                        end
                        ct-builtin-op
                    end
                    tok sa @ ! tok-len sn @ !
                end
                ret
            end
            a @ n @ "literal" s= if
                k @ 0 == if
                    1 v @ cg-op ret
                end
                k @ 1 == if
                    1 v @ ct-const-op ret
                end
                r @ k @ op-kind-error
            end
            "ct-op-emit: an op l2s does not take" a @ n @ file @ tok-line @ fail-at
        end
    end
end

# rec kind payload --: an op compile-time code emits, logged
word lg-ct-op
    with r k v in
        r @ str-text
        with a n in
            a @ n @ "branch_zero" s= if 4 v @ str-text lg-op ret end
            a @ n @ "jump" s= if 5 v @ str-text lg-op ret end
            a @ n @ "label" s= if 6 v @ str-text lg-op ret end
            a @ n @ "for_begin" s= if 7 k @ v @ loop-labels 2drop lg-op ret end
            a @ n @ "for_end" s= if 8 k @ v @ loop-labels 2drop lg-op ret end
            a @ n @ "for_drop" s= if 15 lg-op0 ret end
            a @ n @ "list_begin" s= if 13 lg-op0 ret end
            a @ n @ "list_end" s= if 14 lg-op0 ret end
            a @ n @ "ret" s= if 9 lg-op0 ret end
            a @ n @ "literal" s= if
                k @ 0 == if 1 v @ 0 lg-op ret end
                k @ 1 == if 2 lg-op0 ret end
                0 lg-op0 ret
            end
            a @ n @ "word" s= k @ 1 == and if 3 v @ str-text lg-op ret end
            a @ n @ "word_ptr" s= k @ 1 == and if 12 v @ str-text lg-op ret end
            0 lg-op0
        end
    end
end

# rec kind payload --
word emit-op
    ct-target @ if
        cg-emit-op ret
    end
    # (the op is built first, as l2c builds it)
    with r k v in
        r @ str-text
        with a n in
            a @ n @ "label" s= a @ n @ "jump" s= or a @ n @ "branch_zero" s= or k @ 1 != and if
                r @ k @ op-kind-error
            end
        end
        r @ k @ v @ lg-ct-op
        r @ k @ v @
    end
    ctl-n @ 0 == if
        "ct-op-emit: outside a definition" fail-tok
    end
    asm-emit-op
end

# kind payload --: a close operation placed
word op-desc
    swap 8 != if
        "a frame's close op is not a usable op" fail-tok
    end
    with d in
        d @ "op" map-lookup drop
        with k v in
            k @ 1 != if
                "a frame's close op is not a usable op" fail-tok
            end
            v @ d @ "data" map-lookup drop emit-op
        end
    end
end

# map --: a frame's end: its close operations placed
word frame-close
    with m in
        m @ frame-type
        with ta tn in
            ta @ tn @ "begin" s= if
                "'begin' loops close with 'again', not 'end'" fail-tok
            end
            ta @ tn @ "while_open" s= if
                "'while' loop has no 'do': write 'while <condition> do <body> end'" fail-tok
            end
        end
        m @ "close_ops" map-lookup drop
        with k l in
            k @ 7 == if
                ret
            end
            k @ 2 != if
                "control frame field 'close_ops' must be a list or nil" fail-tok
            end
            0
            with i in
                while i @ l @ @ < do
                    l @ i @ list-at val@ op-desc
                    i i @ 1 + !
                end
            end
        end
    end
end

# -- map|0: the innermost block of the body, when compile-time code opened it
word ctl-top-frame
    ctl-n @ ctl-base @ > if
        ctl-n @ 1 - 48 * ctl-fr + @ ret
    end
    0
end

word close-ctl-frame
    ctl-top-frame
    ctl-n ctl-n @ 1 - !
    frame-close
end

# -- flag: the blocks an end closes besides its own (see end-rules): those
# compile-time code opened closed here; 1 when the body's own is one
word settle
    while pending @ 0 > do
        pending pending @ 1 - !
        ctl-top-frame 0 == if
            1 ret
        end
        close-ctl-frame
    end
    0
end

# i -- addr n: the type of block i, as l2c names it
word ctl-type-name
    with i in
        i @ 48 * ctl-fr + 8 + @
        match
            [1] => "begin"
            [6] => "begin"
            [2] => "for"
            [3] => "loop"
            [4] => "with"
            [5] => "match"
            [_] =>
                i @ 16 * ctl + @ 1 == if
                    i @ 48 * ctl-fr + 16 + @ -1 == if
                        "if" ret
                    end
                    "else" ret
                end
                "block"
        end
    end
end

# i -- map: block i, the compiler's own, as compile-time code sees it
word builtin-frame
    map-make
    with i m in
        m @ "type" 1 i @ ctl-type-name ct-str map-sput
        m @ "line" 0 i @ 48 * ctl-fr + 24 + @ map-sput
        m @ "column" 0 i @ 48 * ctl-fr + 40 + @ map-sput
        m @
    end
end

# map --: ct-control-push
word frame-push
    map-copy
    with m in
        m @ "line" map-lookup drop drop
        m @ "column" map-lookup drop drop
        with lk ck in
            lk @ 0 != ck @ 0 != or if
                m @ "line" 0 tok-line @ map-sput
                m @ "column" 0 tok-column map-sput
            end
        end
        ct-target @ if
            cgf-n @ 16 * cgf +
            dup m @ !
            8 + cg-mdepth @ !
            cgf-n cgf-n @ 1 + !
            ret
        end
        ctl-n @ 0 == if
            "ct-control-push: outside a definition" fail-tok
        end
        m @ frame-type
        with ta tn in
            ctl-n @ 16 * ctl +
            dup ta @ tn @ "if" s= ta @ tn @ "else" s= or if 1 else 2 end !
            8 + 0 !
        end
        ctl-n @ 48 * ctl-fr +
        dup m @ !
        dup 8 + 0 !
        dup 16 + -1 !
        dup 24 + m @ "line" map-lookup drop swap drop !
        dup 32 + wdepth @ !
        40 + m @ "column" map-lookup drop swap drop !
        ctl-n ctl-n @ 1 + !
    end
end

# -- map: ct-control-pop
word frame-pop
    ct-target @ if
        cgf-n @ cgf-floor @ <= if
            "ct-control-pop: control stack underflow" fail-tok
        end
        cgf-n cgf-n @ 1 - !
        cgf-n @ 16 * cgf + @ map-copy ret
    end
    ctl-n @ ctl-base @ 1 + <= if
        "ct-control-pop: control stack underflow" fail-tok
    end
    ctl-top-frame
    dup 0 == if
        "ct-control-pop: a block the compiler opened (compile-time code closes only its own)" fail-tok
    end
    ctl-n ctl-n @ 1 - !
    map-copy
end

# -- kind payload: ct-control-peek
word frame-peek
    ct-target @ if
        cgf-n @ cgf-floor @ <= if
            7 0 ret
        end
        8 cgf-n @ 1 - 16 * cgf + @ map-copy ret
    end
    ctl-n @ ctl-base @ 1 + <= if
        7 0 ret
    end
    ctl-top-frame
    dup if
        8 swap map-copy ret
    end
    drop
    8 ctl-n @ 1 - builtin-frame
end

word frame-depth
    ct-target @ if
        cgf-n @ cgf-floor @ - ret
    end
    ctl-n @ ctl-base @ - 1 - 0 max
end

# isbreak -- flag: a break or continue of a loop compile-time code opened
# in the program, when one is the innermost
word asm-frame-exit
    ctl-n @ brk @ 0 < if ctl-base @ else loop-ctl @ 1 + end
    with isbreak i lo in
        begin
            i i @ 1 - !
            i @ lo @ < if
                0 ret
            end
            i @ 48 * ctl-fr + @
            with fm in
                fm @ if
                    fm @ frame-loop-kind
                    with fk in
                        fk @ if
                            wdepth @ i @ 48 * ctl-fr + 32 + @ - unwind
                            fm @ isbreak @ fk @ frame-target
                            with ta tn in
                                isbreak @ fk @ 1 == and if
                                    "    add r13, 8" say
                                end
                                "    jmp " type ta @ tn @ type nl
                            end
                            1 ret
                        end
                    end
                end
            end
        again
    end
end

# isbreak -- flag: the same in compile-time code being compiled
word cg-frame-exit
    cgf-n @
    with isbreak i in
        begin
            i i @ 1 - !
            i @ cg-loopf @ < if
                0 ret
            end
            i @ 16 * cgf + @
            with fm in
                fm @ frame-loop-kind
                with fk in
                    fk @ if
                        cg-mdepth @ i @ 16 * cgf + 8 + @ - for
                            21 0 cg-op
                        end
                        fm @ isbreak @ fk @ frame-target
                        with ta tn in
                            isbreak @ fk @ 1 == and if
                                15 ct-builtin-op
                            end
                            5 ta @ tn @ cg-label cg-jump-to
                        end
                        1 ret
                    end
                end
            end
        again
    end
end

# The built-ins

word b-frame-new
    1 cpop-kind map-make
    with r m in
        m @ "type" 1 r @ map-sput
        8 m @ cpush
    end
end

word b-control-set
    cpop 1 cpop-kind 8 cpop-kind
    with vk vp key m in
        m @ 1 key @ vk @ vp @ map-put
        8 m @ cpush
    end
end

# flag --: ct-control-get (with the flag) or ct-control-get?
word b-control-get
    1 cpop-kind 8 cpop-kind
    with wantflag key m in
        m @ key @ str-text map-lookup
        wantflag @ if
            rot rot cpush cpush-int
        else
            drop cpush
        end
    end
end

word b-add-close-op
    cpop 1 cpop-kind 8 cpop-kind
    with dk dp op m in
        op @ @ 0 == if
            "ct-control-add-close-op: op name must not be empty" fail-tok
        end
        map-make
        with d in
            d @ "op" 1 op @ map-sput
            d @ "data" dk @ dp @ map-sput
            m @ close-ops 8 d @ list-push
        end
        8 m @ cpush
    end
end

word b-label-new
    cpop-text label-new 1 swap cpush
end

word b-op-emit
    cpop 1 cpop-kind
    with dk dp r in
        r @ @ 0 == if
            "ct-op-emit: op name must not be empty" fail-tok
        end
        r @ dk @ dp @ emit-op
    end
end

word b-block-opener
    cpop-text swap drop 0 == if
        "ct-parser-register-block-opener: op name must not be empty" fail-tok
    end
end

# set --: ct-control-register-override (1) or -unregister-override (0)
word b-override
    cpop-text
    with doset a n in
        a @ n @ override-name? not if
            "ct-control-register-override: only if, else, for, while, and do can be overridden"
            a @ n @ file @ tok-line @ fail-at
        end
        a @ n @ find-name
        with e in
            e @ 0 == if
                doset @ if
                    "ct-control-register-override: no word of that name"
                    a @ n @ file @ tok-line @ fail-at
                end
                ret
            end
            doset @ if
                e @ 112 + dup @ 32 bor !
            else
                e @ 112 + dup @ dup 32 band - !
            end
        end
    end
end

# ---- Rewrites
#
# Reader and grammar rewrites, as l2c's: a rule's pattern is matched on the
# tokens from the one the parser dispatches (reader rules first, then
# grammar rules), and the tokens it matched are replaced by its
# replacement, read next.  A rule (a record of 144 bytes): 0 its id, 8 its
# stage (0 reader, 1 grammar), 16 its order, 24 its name, 32 and 40 its
# pattern and replacement (lists of strings, as given), 48 its elements
# (56 bytes each: kind 0 a literal, 1 *, 2 a capture; its text or name; a
# constraint as match's; negated; the least and the most it takes, -1 no
# bound; whether a capture is a sequence) and 56 their number, 64 for each
# element the least number of tokens the elements from it on take, 72 the
# replacement's parts (16 bytes: 0 a literal, 1 a capture's token, 2 a
# capture's tokens; the text or name) and 80 their number, 88 its
# priority, 96 whether it is enabled, 104 its pipeline, 112 its guard (0:
# none), 120 the language pack that owns it (0: none), 128 how often it
# applied.  The rules of a stage are kept by priority, then order.  A
# handle is a value of kind 9 (a rule's id).
#
# A body read later (a compile-time word's, an inline word's) is read with
# the rules in force at its definition: when they change, the bodies
# defined since the last change are searched for a match of them; with
# none, a body is read without rewrites (its record's rule epoch -1), else
# reading it is an error (-2).

# stage -- addr: the stage's rules
word rw-arr 0x80000 * rw-rules + end

# stage -- addr: their number
word rw-n 8 * rw-nrules + end


word rw-init
    rw-ready @ if
        ret
    end
    rw-ready 1 !
    rw-max 100000 !
    rw-loopdet 1 !
    2
    for
        list-make
        dup 1 "default" ct-str list-push
        r@ 1 - 8 * rw-pipes + swap !
    end
end

# --: the rules change: the bodies read later classified first
word rw-changed
    rw-init
    rw-classify
    rw-epoch rw-epoch @ 1 + !
end

# stage -- addr n
word stage-name
    if "grammar" else "reader" end
end

# addr n rule --: (fails) "STAGE rewrite 'NAME' (handle ID) MSG"
word rw-fail
    with ma mn r in
        ct-tb-n @
        with s in
            r @ 8 + @ stage-name tb-append " rewrite '" tb-append r @ 24 + @ str-text tb-append
            "' (handle " tb-append r @ @ tb-dec ") " tb-append ma @ mn @ tb-append
            s @ tb-take str-text 0 0 file @ tok-line @ fail-at
        end
    end
end

# addr n --: (fails)
word rw-error 0 0 file @ tok-line @ fail-at end

word c-digit? dup '0' >= swap '9' <= and end

# addr n -- flag: $NAME, $*NAME or $NUMBER, with :CONSTRAINT (cp-var,
# cp-name, cp-cons: whether it is $*, the name, the constraint or 0)
word capture-parts
    1
    with a n i in
        cp-var 0 !
        a @ n @ i @ byte-at '*' == if
            cp-var 1 !
            i i @ 1 + !
        end
        i @
        with st in
            a @ n @ i @ byte-at
            with c in
                c @ c-digit? if
                    while a @ n @ i @ byte-at c-digit? do
                        i i @ 1 + !
                    end
                else
                    c @ c-alpha? c @ '_' == or not if
                        0 ret
                    end
                    begin
                        a @ n @ i @ byte-at
                        with d in
                            d @ c-alpha? d @ c-digit? or d @ '_' == or not if
                                break
                            end
                        end
                        i i @ 1 + !
                    again
                end
            end
            cp-name a @ st @ + i @ st @ - ct-str !
            cp-cons 0 !
            i @ n @ < if
                a @ i @ + c@ ':' != if
                    0 ret
                end
                cp-cons a @ i @ + 1 + n @ i @ - 1 - ct-str !
            end
            1
        end
    end
end

# c -- flag
word quant? dup '?' == over '*' == or swap '+' == or end

# el q --: the element's least and most count for its quantifier
word quantify
    with el q in
        el @ 32 + 1 ! el @ 40 + 1 !
        q @ '?' == if
            el @ 32 + 0 !
        end
        q @ '*' == if
            el @ 32 + 0 ! el @ 40 + -1 !
        end
        q @ '+' == if
            el @ 40 + -1 !
        end
    end
end

# rec addr n --: (fails) the element is invalid
word rw-bad-piece
    with r ma mn in
        ct-tb-n @
        with s in
            "invalid rewrite pattern element '" tb-append r @ str-text tb-append "': " tb-append
            ma @ mn @ tb-append
            s @ tb-take str-text rw-error
        end
    end
end

# rec el --: a pattern's element read
word rw-parse-piece
    with r el in
        r @ str-text
        with a n in
            n @ 0 == if
                r @ "pattern elements must be nonempty strings" rw-bad-piece
            end
            el @ 16 + 0 ! el @ 24 + 0 ! el @ 48 + 0 !
            a @ c@ '!' == n @ 1 > and if
                el @ 24 + 1 !
                a a @ 1 + ! n n @ 1 - !
            end
            a @ c@ '\\' == if
                n @ 1 == if
                    r @ "an element of only '\\' is invalid" rw-bad-piece
                end
                el @ 0 ! el @ 8 + a @ 1 + n @ 1 - ct-str ! el @ 32 + 1 ! el @ 40 + 1 !
                ret
            end
            a @ c@ '$' == n @ 1 > and if
                0
                with q in
                    n @ 2 > if
                        a @ n @ + 1 - c@ quant? if
                            q a @ n @ + 1 - c@ !
                            n n @ 1 - !
                        end
                    end
                    a @ n @ capture-parts not if
                        r @ "malformed capture; write '\\' before it to match the text literally" rw-bad-piece
                    end
                    cp-cons @ if
                        cp-cons @ str-text constraint-id
                        with cid in
                            cid @ 9 == if
                                r @ "the 'syntax' constraint is only valid in match patterns; rewrites see Tokens"
                                rw-bad-piece
                            end
                            cid @ 0 == if
                                r @ "unknown constraint; use one of any, char, float, ident, int, literal, number, string"
                                rw-bad-piece
                            end
                            el @ 16 + cid @ !
                        end
                    end
                    el @ 24 + @ if
                        cp-var @ q @ 0 != or if
                            r @ "negation cannot combine with a variadic capture or a quantifier" rw-bad-piece
                        end
                    end
                    cp-var @ q @ 0 != and if
                        r @ "a '$*' sequence capture cannot take a quantifier" rw-bad-piece
                    end
                    el @ 2 ! el @ 8 + cp-name @ !
                    el @ 24 + @ if
                        el @ 32 + 1 ! el @ 40 + 1 !
                        ret
                    end
                    cp-var @ if
                        el @ 32 + 0 ! el @ 40 + -1 ! el @ 48 + 1 !
                        ret
                    end
                    el @ q @ quantify
                    el @ 48 + q @ 0 != !
                end
                ret
            end
            a @ n @ "*" s= if
                el @ 24 + @ if
                    r @ "the wildcard '*' cannot be negated" rw-bad-piece
                end
                el @ 1 ! el @ 8 + "*" ct-str ! el @ 32 + 1 ! el @ 40 + 1 !
                ret
            end
            0
            with q in
                n @ 1 > if
                    a @ n @ + 1 - c@ quant? if
                        q a @ n @ + 1 - c@ !
                        n n @ 1 - !
                        a @ n @ "*" s= if
                            r @ "the wildcard '*' cannot take a quantifier; write '\\*' for a literal '*'" rw-bad-piece
                        end
                        el @ 24 + @ if
                            r @ "negation cannot combine with a quantifier" rw-bad-piece
                        end
                    end
                end
                el @ 0 ! el @ 8 + a @ n @ ct-str !
                el @ q @ quantify
            end
        end
    end
end

# kind payload addr n -- list: a list of strings (copied; what it is, for
# the message)
word rw-strings
    with k v wa wn in
        k @ 2 != if
            ct-tb-n @
            with s in
                "rewrite " tb-append wa @ wn @ tb-append " must be a list of strings" tb-append
                s @ tb-take str-text rw-error
            end
        end
        0
        with i in
            while i @ v @ @ < do
                v @ i @ list-at @ 1 != if
                    ct-tb-n @
                    with s in
                        "rewrite " tb-append wa @ wn @ tb-append
                        " must be a list of strings, got another value in it" tb-append
                        s @ tb-take str-text rw-error
                    end
                end
                i i @ 1 + !
            end
        end
        v @ list-copy
    end
end

# rule name-rec -- multi|-1: the shape of the capture of that name
word rw-shape
    -1
    with r nm shape in
        0
        with i in
            while i @ r @ 56 + @ < do
                r @ 48 + @ i @ 56 * +
                with el in
                    el @ @ 2 == el @ 24 + @ 0 == and if
                        el @ 8 + @ str-text nm @ str-text s= if
                            shape el @ 48 + @ !
                        end
                    end
                end
                i i @ 1 + !
            end
        end
        shape @
    end
end

# rule --: (fails) when a capture's name binds two shapes
word rw-check-shapes
    with r in
        0
        with j in
            while j @ r @ 56 + @ < do
                r @ 48 + @ j @ 56 * +
                with a in
                    a @ @ 2 == a @ 24 + @ 0 == and if
                        0
                        with k in
                            while k @ j @ < do
                                r @ 48 + @ k @ 56 * +
                                with b in
                                    b @ @ 2 == b @ 24 + @ 0 == and if
                                        a @ 8 + @ str-text b @ 8 + @ str-text s=
                                        a @ 48 + @ b @ 48 + @ != and if
                                            ct-tb-n @
                                            with s in
                                                "rewrite capture '" tb-append a @ 8 + @ str-text tb-append
                                                "' mixes single-token and sequence shapes" tb-append
                                                s @ tb-take str-text rw-error
                                            end
                                        end
                                    end
                                end
                                k k @ 1 + !
                            end
                        end
                    end
                end
                j j @ 1 + !
            end
        end
    end
end

# rule rec p --: a replacement's element read
word rw-parse-repl
    with r t p in
        t @ str-text
        with a n in
            n @ 0 == if
                "rewrite replacement elements must be nonempty strings" rw-error
            end
            a @ c@ '\\' == if
                n @ 1 == if
                    "a replacement element of only '\\' is invalid" rw-error
                end
                p @ 0 ! p @ 8 + a @ 1 + n @ 1 - ct-str !
                ret
            end
            a @ c@ '$' != n @ 1 == or if
                p @ 0 ! p @ 8 + t @ !
                ret
            end
            a @ n @ capture-parts cp-cons @ 0 == and not if
                ct-tb-n @
                with s in
                    "invalid replacement reference '" tb-append a @ n @ tb-append
                    "': references are '$name' or '$*name' without a constraint; write '\\" tb-append
                    a @ n @ tb-append "' for the literal" tb-append
                    s @ tb-take str-text rw-error
                end
            end
            r @ cp-name @ rw-shape
            with shape in
                shape @ 0 < if
                    ct-tb-n @
                    with s in
                        "replacement reference '" tb-append a @ n @ tb-append
                        "' is not bound by the pattern" tb-append
                        s @ tb-take str-text rw-error
                    end
                end
                shape @ cp-var @ != if
                    ct-tb-n @
                    with s in
                        "replacement reference '" tb-append a @ n @ tb-append
                        cp-var @ if
                            "' needs a sequence capture; it binds one token" tb-append
                        else
                            "' needs a single-token capture; it binds a sequence" tb-append
                        end
                        s @ tb-take str-text rw-error
                    end
                end
                p @ cp-var @ if 2 else 1 end !
                p @ 8 + cp-name @ !
            end
        end
    end
end

# pattern replacement -- rule
word rw-compile
    144 ct-alloc
    with pat rep r in
        r @ 32 + pat @ ! r @ 40 + rep @ !
        r @ 56 + pat @ @ !
        r @ 48 + pat @ @ 1 max 56 * ct-alloc !
        0 0
        with total i in
            while i @ pat @ @ < do
                pat @ i @ list-at 8 + @ r @ 48 + @ i @ 56 * + rw-parse-piece
                total total @ r @ 48 + @ i @ 56 * + 32 + @ + !
                i i @ 1 + !
            end
            r @ rw-check-shapes
            total @ 1 < if
                "a rewrite pattern must match at least one token" rw-error
            end
        end
        r @ 64 + pat @ @ 1 + 8 * ct-alloc !
        r @ 64 + @ pat @ @ 8 * + 0 !
        pat @ @
        for
            r @ 64 + @ r@ 1 - 8 * +
            dup 8 + @ r @ 48 + @ r@ 1 - 56 * + 32 + @ + !
        end
        r @ 80 + rep @ @ !
        r @ 72 + rep @ @ 1 max 16 * ct-alloc !
        0
        with i in
            while i @ rep @ @ < do
                r @ rep @ i @ list-at 8 + @ r @ 72 + @ i @ 16 * + rw-parse-repl
                i i @ 1 + !
            end
        end
        r @ 88 + 0 ! r @ 96 + 1 ! r @ 104 + "default" ct-str ! r @ 112 + 0 ! r @ 120 + 0 !
        r @ 128 + 0 !
        r @
    end
end

# a b -- flag: rule a goes before rule b
word rw-before?
    with a b in
        a @ 88 + @ b @ 88 + @ != if
            a @ 88 + @ b @ 88 + @ > ret
        end
        a @ 16 + @ b @ 16 + @ <
    end
end

# stage --: its rules by priority, then order
word rw-sort
    dup rw-arr swap rw-n @
    with arr n in
        1
        with i in
            while i @ n @ < do
                arr @ i @ 8 * + @ i @
                with x j in
                    begin
                        j @ 0 == if
                            break
                        end
                        x @ arr @ j @ 1 - 8 * + @ rw-before? not if
                            break
                        end
                        arr @ j @ 8 * + arr @ j @ 1 - 8 * + @ !
                        j j @ 1 - !
                    again
                    arr @ j @ 8 * + x @ !
                end
                i i @ 1 + !
            end
        end
    end
end

# stage name|0 pattern replacement owner|0 -- id
word rw-register
    with st nm pat rep own in
        rw-changed
        pat @ rep @ rw-compile
        with r in
            r @ 8 + st @ !
            rw-next rw-next @ 1 + !
            r @ rw-next @ !
            r @ 16 + rw-next @ !
            nm @ 0 == if
                ct-tb-n @
                with s in
                    st @ stage-name tb-append "-rewrite-" tb-append rw-gen @ tb-dec
                    rw-gen rw-gen @ 1 + !
                    nm s @ tb-take !
                end
            end
            r @ 24 + nm @ !
            r @ 120 + own @ !
            st @ rw-arr st @ rw-n @ 8 * + r @ !
            st @ rw-n dup @ 1 + !
            rw-total rw-total @ 1 + !
            st @ rw-sort
            r @ @
        end
    end
end

# id -- rule|0
word rw-resolve
    with id in
        0
        with st in
            while st @ 2 < do
                0
                with i in
                    while i @ st @ rw-n @ < do
                        st @ rw-arr i @ 8 * + @
                        dup @ id @ == if
                            ret
                        end
                        drop
                        i i @ 1 + !
                    end
                end
                st st @ 1 + !
            end
        end
        0
    end
end

# stage addr n -- flag: the pipeline is active
word pipe-active?
    with st a n in
        st @ 8 * rw-pipes + @
        0
        with l i in
            while i @ l @ @ < do
                l @ i @ list-at 8 + @ str-text a @ n @ s= if
                    1 ret
                end
                i i @ 1 + !
            end
        end
        0
    end
end

# rule -- flag
word rw-eligible?
    with r in
        r @ 96 + @ 0 == if
            0 ret
        end
        r @ 8 + @ r @ 104 + @ str-text pipe-active? not if
            0 ret
        end
        r @ 120 + @ 0 == if
            1 ret
        end
        r @ 120 + @ pack-active?
    end
end

# ---- Matching, on a window of the parser's tokens (tw: 80 bytes each,
# the lexeme and the input's state after it)

# --: the window starts at the parser's token
word tw-start
    tw dup tok @ ! dup 8 + tok-len @ ! 16 + lex-save
    tw-n 1 ! tw-eof 0 !
end

# i -- flag: token i is there (read when it is needed)
word tw-has
    with i in
        begin
            i @ tw-n @ < if
                1 ret
            end
            tw-eof @ if
                0 ret
            end
            tw-n @ 1 - 80 * tw + 16 + lex-load
            token
            tok-len @ 0 == if
                tw-eof 1 !
                0 ret
            end
            tw-n @ 80 * tw +
            dup tok @ ! dup 8 + tok-len @ ! 16 + lex-save
            tw-n tw-n @ 1 + !
        again
    end
end

# n -- flag: at least n tokens
word tw-avail?
    dup 0 <= if
        drop 1 ret
    end
    1 - tw-has
end

# i -- addr n
word tw-lexeme 80 * tw + dup @ swap 8 + @ end

# i j -- flag
word tw-same tw-lexeme rot tw-lexeme s= end

# el i -- flag: the element takes token i
word rw-accepts
    with el i in
        i @ tw-lexeme
        with a n in
            # (l2c reads a quotation as its backticks and tokens: a match
            # that takes one is an error, see rw-quoted)
            a @ c@ '`' == rw-sim @ 0 == and if
                el @ @ 0 == if
                    el @ 8 + @ str-text drop c@ '`' == if
                        "l2s does not take a rewrite rule that would see a quotation" rw-error
                    end
                    0 ret
                end
                el @ @ 1 == el @ 16 + @ 2 < or ret
            end
            el @ @ 0 == if
                a @ n @ el @ 8 + @ str-text s= ret
            end
            el @ @ 1 == el @ 16 + @ 2 < or if
                1 ret
            end
            a @ n @ el @ 16 + @ lexeme-kind?
        end
    end
end

# name -- i|-1: the capture of that name
word cap-find
    with nm in
        0
        with i in
            while i @ rw-ncap @ < do
                i @ 32 * rw-caps + @ str-text nm @ str-text s= if
                    i @ ret
                end
                i i @ 1 + !
            end
        end
        -1
    end
end

# el pos count -- flag: the element's capture of those tokens (a name bound
# again must take the same lexemes)
word cap-bind
    with el pos cnt in
        el @ @ 2 != if
            1 ret
        end
        el @ 8 + @ cap-find
        with at in
            at @ 0 >= if
                at @ 32 * rw-caps +
                with c in
                    c @ 8 + @ if
                        c @ 24 + @ cnt @ != if
                            0 ret
                        end
                        0
                        with k in
                            while k @ cnt @ < do
                                c @ 16 + @ k @ + pos @ k @ + tw-same not if
                                    0 ret
                                end
                                k k @ 1 + !
                            end
                        end
                        1 ret
                    end
                    c @ 16 + @ pos @ tw-same ret
                end
            end
            rw-ncap @ 32 * rw-caps +
            dup el @ 8 + @ !
            dup 8 + el @ 48 + @ !
            dup 16 + pos @ !
            24 + cnt @ !
            rw-ncap rw-ncap @ 1 + !
            1
        end
    end
end

# rule i pos -- end flag: elements i on matched from token pos (a
# repetition takes as many as it can first)
word rw-step
    with rule i pos in
        i @ rule @ 56 + @ == if
            pos @ 1 ret
        end
        rule @ 48 + @ i @ 56 * +
        rule @ 64 + @ i @ 1 + 8 * + @
        with el msuf in
            pos @ el @ 32 + @ + msuf @ + tw-avail? not if
                0 0 ret
            end
            el @ 24 + @ if
                el @ pos @ rw-accepts if
                    0 0 ret
                end
                rule @ i @ 1 + pos @ 1 + rw-step ret
            end
            0
            with cnt in
                begin
                    el @ 40 + @ -1 != if
                        cnt @ el @ 40 + @ >= if
                            break
                        end
                    end
                    pos @ cnt @ + msuf @ + 1 + tw-avail? not if
                        break
                    end
                    el @ pos @ cnt @ + rw-accepts not if
                        break
                    end
                    cnt cnt @ 1 + !
                again
                cnt @ el @ 32 + @ < if
                    0 0 ret
                end
                while cnt @ el @ 32 + @ >= do
                    rw-ncap @
                    with saved in
                        el @ pos @ cnt @ cap-bind if
                            rule @ i @ 1 + pos @ cnt @ + rw-step if
                                1 ret
                            end
                            drop
                        end
                        rw-ncap saved @ !
                    end
                    cnt cnt @ 1 - !
                end
                0 0
            end
        end
    end
end

# a n --: a token of the replacement's text (it must read back as itself)
word rw-put
    with a n in
        lex-state
        cur a @ ! src-end a @ n @ + ! mfloor mdepth @ !
        token
        tok @ a @ == tok-len @ n @ == and
        token tok-len @ 0 == and
        with ok in
            lex-leave
            ok @ not if
                "l2s does not take a rewrite's token that does not read back as one token" a @ n @
                file @ tok-line @ fail-at
            end
        end
        a @ n @ tb-append " " tb-append
    end
end

# start end -- list: the window's tokens start to end, as strings
word tw-strings
    list-make
    with a b l in
        a @
        with i in
            while i @ b @ < do
                l @ 1 i @ tw-lexeme ct-str list-push
                i i @ 1 + !
            end
        end
        l @
    end
end

# rule -- list: the replacement's lexemes
word rw-lexemes
    list-make
    with r out in
        0
        with i in
            while i @ r @ 80 + @ < do
                r @ 72 + @ i @ 16 * +
                with p in
                    p @ @ 0 == if
                        out @ 1 p @ 8 + @ list-push
                    else
                        p @ 8 + @ cap-find 32 * rw-caps +
                        with c in
                            c @ 8 + @ if
                                0
                                with k in
                                    while k @ c @ 24 + @ < do
                                        out @ 1 c @ 16 + @ k @ + tw-lexeme ct-str list-push
                                        k k @ 1 + !
                                    end
                                end
                            else
                                out @ 1 c @ 16 + @ tw-lexeme ct-str list-push
                            end
                        end
                    end
                end
                i i @ 1 + !
            end
        end
        out @
    end
end

# rule end -- flag: the rule's guard (none: 1) takes the match
word guard-ok?
    with r en in
        r @ 112 + @ 0 == if
            1 ret
        end
        r @ 112 + @ str-text find-name
        dup 0 == if
            "guard: the word is not defined" r @ rw-fail
        end
        map-make
        with e m in
            m @ "stage" 1 r @ 8 + @ stage-name ct-str map-sput
            m @ "handle" 9 r @ @ map-sput
            m @ "rule" 1 r @ 24 + @ map-sput
            m @ "pattern" 2 r @ 32 + @ list-copy map-sput
            m @ "replacement" 2 r @ 40 + @ list-copy map-sput
            map-make
            with cm in
                0
                with i in
                    while i @ rw-ncap @ < do
                        i @ 32 * rw-caps +
                        with c in
                            c @ 8 + @ if
                                cm @ c @ @ str-text 2 c @ 16 + @ dup c @ 24 + @ + tw-strings map-sput
                            else
                                cm @ c @ @ str-text 1 c @ 16 + @ tw-lexeme ct-str map-sput
                            end
                        end
                        i i @ 1 + !
                    end
                end
                m @ "captures" 8 cm @ map-sput
            end
            ct-sp @
            with sp0 in
                8 m @ cpush
                e @ ct-call
                ct-sp @ sp0 @ 16 + != if
                    "guard: stack effect must be 'payload -- applies?' with an integer or boolean result" r @ rw-fail
                end
                cpop swap 0 != if
                    "guard: stack effect must be 'payload -- applies?' with an integer or boolean result" r @ rw-fail
                end
                0 !=
            end
        end
    end
end

# count limit rule --: (fails) when the budget is spent
word rw-budget
    with cnt lim r in
        cnt @ lim @ >= if
            ct-tb-n @
            with s in
                "rewrite step budget (" tb-append lim @ tb-dec ") exhausted: " tb-append
                r @ 8 + @ stage-name tb-append " rewrite '" tb-append r @ 24 + @ str-text tb-append
                "' (handle " tb-append r @ @ tb-dec ") matched after " tb-append cnt @ tb-dec
                " committed application(s)" tb-append
                s @ tb-take str-text rw-error
            end
        end
    end
end

# rule end --: the match taken: the tokens matched replaced in the input
word rw-commit
    with r en in
        rw-count @ rw-max @ r @ rw-budget
        rw-count rw-count @ 1 + !
        r @ 128 + dup @ 1 + !
        nsubs @ 0 > events-off @ not and if
            r @ r @ rw-lexemes en @ rw-applied
        end
        r @ rw-lexemes ct-tb-n @
        with l s in
            0
            with i in
                while i @ l @ @ < do
                    l @ i @ list-at 8 + @ str-text rw-put
                    i i @ 1 + !
                end
            end
            s @ tb-take
        end
        en @ 1 - 80 * tw + 16 + lex-load
        dup @ 0 > if
            str-text over + push-input
        else
            drop
        end
    end
end

# rule after end --: a rewrite the parser applied, published
# (rewrite.applied, as l2c's: its stage, handle, rule, the tokens before and
# after, its priority, and where its first token is)
word rw-applied
    with r after en in
        map-make
        with m in
            m @ "stage" 1 r @ 8 + @ stage-name ct-str map-sput
            m @ "handle" 9 r @ @ map-sput
            m @ "rule" 1 r @ 24 + @ map-sput
            m @ "start" 0 0 map-sput
            m @ "end" 0 en @ map-sput
            m @ "before" 2 0 en @ tw-strings map-sput
            m @ "after" 2 after @ list-copy map-sput
            m @ "priority" 0 r @ 88 + @ map-sput
            0 tw-lexeme file @
            with a n f in
                f @ if a @ f @ 40 + @ >= a @ f @ 32 + @ < and else 0 end if
                    m @ "source-origin" 8
                    f @ 40 + @ f @ file-abs-path a @ f @ 40 + @ - dup n @ + text-origin map-sput
                end
            end
            "rewrite.applied" m @ ev-publish
        end
    end
end

# rule end --: the same in a list of lexemes, the patch recorded
word sim-commit
    with r en in
        rw-scount @ rw-slimit @ r @ rw-budget
        rw-scount rw-scount @ 1 + !
        r @ 128 + dup @ 1 + !
        r @ rw-lexemes
        with after in
            map-make
            with m in
                m @ "stage" 1 r @ 8 + @ stage-name ct-str map-sput
                m @ "handle" 9 r @ @ map-sput
                m @ "rule" 1 r @ 24 + @ map-sput
                m @ "start" 0 rw-spos @ map-sput
                m @ "end" 0 rw-spos @ en @ + map-sput
                m @ "before" 2 0 en @ tw-strings map-sput
                m @ "after" 2 after @ list-copy map-sput
                m @ "priority" 0 r @ 88 + @ map-sput
                rw-spatches @ 8 m @ list-push
            end
            rw-slist @ list-make
            with old new in
                0
                with i in
                    while i @ rw-spos @ < do
                        new @ old @ i @ list-at val@ list-push
                        i i @ 1 + !
                    end
                end
                0
                with i in
                    while i @ after @ @ < do
                        new @ after @ i @ list-at val@ list-push
                        i i @ 1 + !
                    end
                end
                rw-spos @ en @ +
                with i in
                    while i @ old @ @ < do
                        new @ old @ i @ list-at val@ list-push
                        i i @ 1 + !
                    end
                end
                rw-slist new @ !
            end
        end
    end
end

# end --: (fails) when the tokens matched have a quotation
word rw-quoted
    rw-sim @ if
        drop ret
    end
    0
    with en i in
        while i @ en @ < do
            i @ tw-lexeme drop c@ '`' == if
                "l2s does not take a rewrite rule that would see a quotation" rw-error
            end
            i i @ 1 + !
        end
    end
end

# stage -- flag: a rule of the stage matched at the window's start (and
# was applied)
word rw-apply
    with st in
        0
        with i in
            while i @ st @ rw-n @ < do
                st @ rw-arr i @ 8 * + @
                with r in
                    r @ rw-eligible? if
                        r @ 64 + @ @ tw-avail? if
                            rw-ncap 0 !
                            r @ 0 0 rw-step if
                                with en in
                                    rw-scanning @ if
                                        1 ret
                                    end
                                    en @ rw-quoted
                                    r @ en @ guard-ok? if
                                        rw-sim @ if
                                            r @ en @ sim-commit
                                        else
                                            r @ en @ rw-commit
                                        end
                                        1 ret
                                    end
                                end
                            else
                                drop
                            end
                        end
                    end
                end
                i i @ 1 + !
            end
        end
        0
    end
end

# -- flag: the rules replaced the input at the token the parser read (it
# reads again)
word rewrite?
    rw-off @ tok-len @ 0 == or if
        0 ret
    end
    rw-total @ if
        tw-start
        0 rw-apply if
            1 ret
        end
        tw 16 + lex-load
    end
    hk-n @ if
        run-hooks if
            1 ret
        end
    end
    rw-total @ if
        tw-start
        1 rw-apply if
            1 ret
        end
        tw 16 + lex-load
    end
    tok-hook @ if
        tok-hook @ str-text find-name
        dup 0 == if
            ct-tb-n @
            with s in
                "[token-hook-handler-invalid] unknown token hook '" tb-append tok-hook @ str-text tb-append
                "'" tb-append
                s @ tb-take str-text rw-error
            end
        end
        drop
        tok-hook @ hook-call if
            1 ret
        end
    end
    0
end

# rec -- flag: a rule in force matches in the body
word rw-scan
    lex-state
    with r c e l d mf t n tl in
        r @ lex-record
        rw-scanning 1 !
        0
        with hit in
            begin
                token
                tok-len @ 0 == if
                    break
                end
                r @ 64 + @ 0 != if
                    tok @ r @ 64 + @ >= if
                        break
                    end
                end
                tw-start
                0 rw-apply if
                    hit 1 ! break
                end
                1 rw-apply if
                    hit 1 ! break
                end
                tw 16 + lex-load
            again
            rw-scanning 0 !
            c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
            hit @
        end
    end
end

# The bodies defined since the last change of the rules that may be read
# later (inline words', and those not compiled to operations yet: any word
# can run at compile time), classified (see above)
word rw-classify
    0
    with i in
        while i @ nwords @ < do
            i @ 128 * dict +
            with e in
                e @ 104 + @
                with r in
                    r @ 0 != if
                        r @ 56 + @ rw-epoch @ == if
                            e @ 32 + @
                            with k in
                                k @ 2 == k @ 3 == or r @ 32 + @ 0 == or if
                                    hooks-live? if
                                        r @ 56 + -2 !
                                    else
                                        rw-total @ 0 == if
                                            r @ 56 + -1 !
                                        else
                                            r @ 56 + r @ rw-scan if -2 else -1 end !
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            i i @ 1 + !
        end
    end
end

# rec --: a compile-time word's or macro's body compiled as it is defined,
# as in l2c: its errors are reported then, and the rewrites and token hooks
# of then apply to it (a word not defined yet is found when it runs)
word ct-eager
    cur @ src-end @ lineno @ file @ mdepth @ tok @ tok-len @ tok-line @
    with r oc oe ol of od ot otl otline in
        r @ ct-code drop
        cur oc @ ! src-end oe @ ! lineno ol @ ! file of @ ! mdepth od @ !
        tok ot @ ! tok-len otl @ ! tok-line otline @ !
    end
end

# rec --: rewriting on or off for the body (an error when the rules in
# force at its definition, changed since, would have changed it)
word rw-for-record
    56 + @
    dup rw-epoch @ == if
        # (with the packs and hooks as they were: the hooks run on it again,
        # see ct-eager)
        drop rw-off 0 ! ret
    end
    -1 == if
        rw-off 1 ! ret
    end
    "l2s cannot read this body: the rewrite rules or token hooks in force at its definition, changed since, would change it"
    fail-tok
end

# --: the window: the list's lexemes from rw-spos on
word sim-window
    rw-slist @ rw-spos @
    with l p in
        0
        with i in
            while p @ i @ + l @ @ < do
                i @ 80 * tw +
                l @ p @ i @ + list-at 8 + @ str-text
                with t ta tn in
                    t @ ta @ ! t @ 8 + tn @ !
                end
                i i @ 1 + !
            end
            tw-n i @ !
        end
        tw-eof 1 !
    end
end

# stage list limit --: ct-rewrite-run-on-list's result and patches
word rw-simulate
    with st l lim in
        rw-sim @ rw-slist @ rw-spos @ rw-scount @ rw-slimit @ rw-spatches @
        with osim ol op oc olim opat in
            rw-sim 1 ! rw-slist l @ list-copy ! rw-spos 0 ! rw-scount 0 ! rw-slimit lim @ !
            rw-spatches list-make !
            while rw-spos @ rw-slist @ @ < do
                sim-window
                st @ rw-apply not if
                    rw-spos rw-spos @ 1 + !
                end
            end
            2 rw-slist @ cpush 2 rw-spatches @ cpush
            rw-sim osim @ ! rw-slist ol @ ! rw-spos op @ ! rw-scount oc @ ! rw-slimit olim @ !
            rw-spatches opat @ !
        end
    end
end

# ---- The built-ins

# -- stage
word cpop-stage
    cpop
    with k v in
        k @ 1 == if
            v @ str-text "reader" s= if
                0 ret
            end
            v @ str-text "grammar" s= if
                1 ret
            end
        end
        "rewrite: stage must be \"reader\" or \"grammar\"" rw-error 0
    end
end

# -- id
word cpop-handle
    cpop swap
    with v k in
        k @ 9 != if
            ct-tb-n @
            with s in
                "[rewrite-handle-invalid] " tb-append tb-top-frame " expects a RewriteHandle, got " tb-append
                k @ kind-text tb-append
                s @ tb-take str-text rw-error
            end
        end
        v @
    end
end

# stage named --
word b-rw-add 0 b-rw-add-own end

# stage named pack? --: (a pack's: its name under the rule's)
word b-rw-add-own
    rw-init
    with st named popack in
        cpop cpop
        with rk rv pk pv in
            0
            named @ if
                drop
                cpop
                with nk nv in
                    nk @ 1 != if 1 else nv @ @ 0 == end if
                        ct-tb-n @
                        with s in
                            "[rewrite-name-invalid] " tb-append tb-top-frame
                            ": rule name must be a nonempty string, got " tb-append nk @ nv @ py-repr
                            s @ tb-take str-text rw-error
                        end
                    end
                    nv @
                end
            end
            with nm in
                pk @ pv @ "pattern" rw-strings rk @ rv @ "replacement" rw-strings
                with pat rep in
                    popack @ if
                        st @ if
                            "ct-lang-add-grammar-rewrite-named"
                        else
                            "ct-lang-add-reader-rewrite-named"
                        end
                        cpop-pack
                    else
                        0
                    end
                    with own in
                        9 st @ nm @ pat @ rep @ own @ rw-register cpush
                    end
                end
            end
        end
    end
end

word b-rw-remove
    rw-init
    cpop-handle
    with id in
        0
        with st in
            while st @ 2 < do
                0
                with i in
                    while i @ st @ rw-n @ < do
                        st @ rw-arr i @ 8 * + @ @ id @ == if
                            rw-changed
                            while i @ 1 + st @ rw-n @ < do
                                st @ rw-arr i @ 8 * + st @ rw-arr i @ 1 + 8 * + @ !
                                i i @ 1 + !
                            end
                            st @ rw-n dup @ 1 - !
                            rw-total rw-total @ 1 - !
                            1 cpush-int ret
                        end
                        i i @ 1 + !
                    end
                end
                st st @ 1 + !
            end
        end
        0 cpush-int
    end
end

# stage --: the rules no pack owns removed
word b-rw-clear
    rw-init
    rw-changed
    0 0 0
    with st kept removed i in
        while i @ st @ rw-n @ < do
            st @ rw-arr i @ 8 * + @
            dup 120 + @ if
                st @ rw-arr kept @ 8 * + swap !
                kept kept @ 1 + !
            else
                drop
                removed removed @ 1 + !
            end
            i i @ 1 + !
        end
        st @ rw-n kept @ !
        rw-total rw-total @ removed @ - !
        removed @ cpush-int
    end
end

# stage --: [{handle, name} ...] in registration order
word b-rw-list -1 rw-listing 2 swap cpush end

# stage pack|-1 -- list: the stage's rules (the pack's; -1: all) as
# [{handle, name} ...], in registration order
word rw-listing
    rw-init
    list-make -1
    with st own l last in
        begin
            0 0
            with best i in
                while i @ st @ rw-n @ < do
                    st @ rw-arr i @ 8 * + @
                    with r in
                        r @ 16 + @ last @ > own @ -1 == r @ 120 + @ own @ == or and if
                            best @ 0 == if
                                best r @ !
                            else
                                r @ 16 + @ best @ 16 + @ < if
                                    best r @ !
                                end
                            end
                        end
                    end
                    i i @ 1 + !
                end
                best @ 0 == if
                    break
                end
                map-make
                with m in
                    m @ "handle" 9 best @ @ map-sput
                    m @ "name" 1 best @ 24 + @ map-sput
                    l @ 8 m @ list-push
                end
                last best @ 16 + @ !
            end
        again
        l @
    end
end

# addr n --: ct-rewrite-rule-set-<prop>
word b-rw-set
    rw-init
    with pa pn in
        cpop cpop-handle
        with vk vv id in
            pa @ pn @ "priority" s= vk @ 0 != and if
                "ct-rewrite-rule-set-priority: priority must be an integer" rw-error
            end
            pa @ pn @ "enabled" s= vk @ 0 != and if
                "ct-rewrite-rule-set-enabled: enabled must be an integer or boolean" rw-error
            end
            pa @ pn @ "pipeline" s= if
                vk @ 1 != if
                    "ct-rewrite-rule-set-pipeline: pipeline must be a nonempty string" rw-error
                end
                vv @ @ 0 == if
                    "ct-rewrite-rule-set-pipeline: pipeline must be a nonempty string" rw-error
                end
            end
            pa @ pn @ "guard" s= vk @ 7 != and if
                vk @ 1 != if
                    "ct-rewrite-rule-set-guard: guard must be nil or a nonempty handler name" rw-error
                end
                vv @ @ 0 == if
                    "ct-rewrite-rule-set-guard: guard must be nil or a nonempty handler name" rw-error
                end
            end
            id @ rw-resolve
            with r in
                r @ 0 == if
                    0 cpush-int ret
                end
                rw-changed
                pa @ pn @ "priority" s= if
                    r @ 88 + vv @ !
                    r @ 8 + @ rw-sort
                end
                pa @ pn @ "enabled" s= if
                    r @ 96 + vv @ 0 != !
                end
                pa @ pn @ "pipeline" s= if
                    r @ 104 + vv @ !
                end
                pa @ pn @ "guard" s= if
                    r @ 112 + vk @ 7 == if 0 else vv @ end !
                end
                1 cpush-int
            end
        end
    end
end

# addr n --: ct-rewrite-rule-get-<prop>
word b-rw-get
    rw-init
    cpop 0
    with pa pn tk tv r in
        tk @ 9 == if
            r tv @ rw-resolve !
        else
            tk @ 1 != if
                "[rewrite-handle-invalid] expected a RewriteHandle or a stage and rule name" rw-error
            end
            tv @ @ 0 == if
                "rule name must be nonempty" rw-error
            end
            cpop-stage 0 0
            with st found i in
                while i @ st @ rw-n @ < do
                    st @ rw-arr i @ 8 * + @
                    dup 24 + @ str-text tv @ str-text s= if
                        r swap !
                        found found @ 1 + !
                    else
                        drop
                    end
                    i i @ 1 + !
                end
                found @ 1 > if
                    "rewrite name is ambiguous" tv @ str-text file @ tok-line @ fail-at
                end
            end
        end
        r @ 0 == if
            7 0 cpush 0 cpush-int ret
        end
        pa @ pn @ "priority" s= if
            r @ 88 + @ cpush-int
        end
        pa @ pn @ "enabled" s= if
            r @ 96 + @ cpush-int
        end
        pa @ pn @ "pipeline" s= if
            1 r @ 104 + @ cpush
        end
        pa @ pn @ "guard" s= if
            r @ 112 + @ if 1 r @ 112 + @ else 7 0 end cpush
        end
        1 cpush-int
    end
end

word b-rw-set-pipeline
    rw-init
    cpop-int 0 != 1 cpop-kind cpop-stage
    with en nm st in
        nm @ @ 0 == if
            "ct-rewrite-set-pipeline-active: pipeline must be a nonempty string" rw-error
        end
        rw-changed
        st @ 8 * rw-pipes + @
        0
        with l i in
            while i @ l @ @ < do
                l @ i @ list-at 8 + @ str-text nm @ str-text s= if
                    en @ not if
                        l @ i @ list-delete
                    end
                    ret
                end
                i i @ 1 + !
            end
            en @ if
                l @ 1 nm @ list-push
            end
        end
    end
end

word b-rw-pipelines
    rw-init
    cpop-stage 8 * rw-pipes + @
    list-make 0
    with src l i in
        while i @ src @ @ < do
            l @ src @ i @ list-at 8 + @ sorted-insert
            i i @ 1 + !
        end
        2 l @ cpush
    end
end

word b-rw-scope-push
    rw-init
    rw-scope @ 0 == if
        rw-scope list-make !
    end
    rw-scope @ 2 rw-pipes @ list-copy list-push
    rw-scope @ 2 rw-pipes 8 + @ list-copy list-push
    rw-scope @ @ 2 / cpush-int
end

word b-rw-scope-pop
    rw-init
    rw-scope @ 0 == if
        0 cpush-int ret
    end
    rw-scope @ @ 0 == if
        0 cpush-int ret
    end
    rw-changed
    rw-scope @
    with l in
        rw-pipes 8 + l @ l @ @ 1 - list-at 8 + @ !
        rw-pipes l @ l @ @ 2 - list-at 8 + @ !
        l @ l @ @ 2 - !
    end
    1 cpush-int
end

# haslimit --: ct-rewrite-run-on-list (0) or -dry-run (1)
word b-rw-run
    rw-init
    with haslimit in
        rw-max @
        haslimit @ if
            drop cpop-int
            dup 0 < if
                "ct-rewrite-dry-run: max_steps must be a nonnegative integer" rw-error
            end
        end
        cpop "lexeme-list" rw-strings cpop-stage
        with lim l st in
            st @ l @ lim @ rw-simulate
        end
    end
end

# (l2s's own limit of nested expansions stays: the value is kept for
# ct-expansion-get-depth-limit)
word b-exp-limit
    cpop-int
    dup 1 < if
        "ct-expansion-set-depth-limit expects a positive integer" rw-error
    end
    exp-limit swap !
end

word b-rw-max-steps
    rw-init
    cpop-int
    dup 0 < if
        "ct-rewrite-set-max-steps: limit must be a nonnegative integer" rw-error
    end
    rw-max swap !
end

# -- : ct-parser-peek: the token offset places on (as l2c reads a
# quotation: its backticks and its tokens), or nil
word b-peek
    flush-direct
    cpop-int
    dup 0 < if
        "ct-parser-peek: offset must not be negative" fail-tok
    end
    lex-state
    with k c e l d mf t n tl in
        begin
            token
            tok-len @ 0 == if
                c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
                7 0 cpush ret
            end
            tok @ c@ '`' == tok-len @ 1 > and if
                tok @ tok-len @ ct-str syntax-tokens
                with q in
                    k @ q @ @ < if
                        q @ k @ list-at val@
                        c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
                        cpush ret
                    end
                    k k @ q @ @ - !
                end
            else
                k @ 0 == if
                    3 tok-value
                    c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
                    cpush ret
                end
                k k @ 1 - !
            end
        again
    end
end

# --: ct-parser-remaining: the tokens left (a quotation counted as l2c
# reads it)
word b-remaining remaining-count cpush-int end

# -- n: the tokens left in the input (none of them read)
word remaining-count
    flush-direct
    tok-count @ lex-state 0
    with tc c e l d mf t n tl cnt in
        begin
            token
            tok-len @ 0 == if
                break
            end
            tok @ c@ '`' == tok-len @ 1 > and if
                cnt cnt @ tok @ tok-len @ ct-str syntax-tokens @ + !
            else
                cnt cnt @ 1 + !
            end
        again
        c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
        tok-count tc @ !
        cnt @
    end
end

# ct-parser-set-pos [* | pos] -> [* | old-pos]: l2s moves to the input's
# end (where ct-parser-inject puts text, compiled after the input) and back

# --: the text compile-time code injected at the input's end, compiled
# after the input
inline word tail-quiet 0x200009d0 end   # the definitions compile-time code registered
                                        # are being compiled

word compile-tail
    tail-quiet @ tail-quiet 1 !
    while tail-n @ 0 > do
        tail-n @ ct-alloc tail-n @
        with t n in
            tail t @ n @ copy-bytes
            tail-n 0 ! at-end 0 !
            cur t @ ! src-end t @ n @ + ! lineno 1 ! file 0 files entry ! mfloor mdepth @ !
            compile-top
            file 0 !
        end
    end
    tail-quiet swap !
end

# --: ct-definition-unregister-by-name: the selected definition taken
# away (the next of the name selected)
word b-unregister
    cpop-target
    with e in
        e @ 0 == if
            0 cpush-int ret
        end
        e @ 32 + @ 1 == if
            0 cpush-int ret
        end
        e @ own-of -1 !
        e @ @ e @ 8 + @ reselect
        1 cpush-int
    end
end

# ---- Language packs
#
# A pack (48 bytes): 0 its name, 8 whether it is active, 16 its metadata
# (a map), 24 and 32 the names of the words and macros it owns and whether
# each is a macro (lists), 40 whether it was removed.  A definition it owns
# (own-tab: each definition's pack, 0 for none, -1 for one unregistered)
# is seen only while it is active.  Its rewrites are its rules (see
# Rewrites), and its token hooks (48 bytes: 0 the id, 8 the pack, 16 the
# handler's name, 24 the priority, 32 whether it is enabled, 40 whether it
# was removed) run on each token the parser dispatches, after the reader
# rewrites: the highest priority (then the latest) first, until one takes
# the token.  A handle of a hook is a value of kind 10 (its id).

# entry -- addr: the definition's pack
word own-of dict - 128 / 8 * own-tab + end

# pack -- flag
word pack-active?
    dup 40 + @ if
        drop 0 ret
    end
    8 + @
end

# entry -- flag: the definition can be seen (unowned, or its pack active)
word entry-eligible?
    own-of @
    dup 0 == if
        drop 1 ret
    end
    dup -1 == if
        drop 0 ret
    end
    pack-active?
end

# addr n --: the name's definition seen chosen again: the eligible one of
# the highest priority, then the newest
word reselect
    over over bucket @ 0
    with a n e best in
        while e @ 0 != do
            e @ @ e @ 8 + @ a @ n @ s= if
                e @ 80 + 0 !
                e @ entry-eligible? if
                    best @ 0 == if
                        best e @ !
                    else
                        e @ 72 + @ best @ 72 + @ > if
                            best e @ !
                        end
                    end
                end
            end
            e e @ 64 + @ !
        end
        best @ if
            best @ 80 + 1 !
        end
    end
end

# addr n pack -- entry|0: the pack's definition of the name
word owned-entry
    with a n p in
        a @ n @ bucket @
        with e in
            while e @ 0 != do
                e @ @ e @ 8 + @ a @ n @ s= e @ own-of @ p @ == and if
                    e @ ret
                end
                e e @ 64 + @ !
            end
        end
        0
    end
end

# name -- pack|0
word lang-find
    0
    with nm i in
        while i @ lp-n @ < do
            i @ 48 * lp-tab +
            with p in
                p @ 40 + @ 0 == if
                    p @ @ str-text nm @ str-text s= if
                        p @ ret
                    end
                end
            end
            i i @ 1 + !
        end
        0
    end
end

# wa wn qa qn -- rec: a nonempty string ("WORD: WHAT must be a nonempty
# string")
word cpop-pack-name
    cpop
    with wa wn qa qn k v in
        k @ 1 != v @ 0 == or if
            1
        else
            v @ @ 0 ==
        end
        if
            ct-tb-n @
            with s in
                wa @ wn @ tb-append ": " tb-append qa @ qn @ tb-append " must be a nonempty string" tb-append
                s @ tb-take str-text rw-error
            end
        end
        v @
    end
end

# wa wn -- pack: a pack's name, of a pack that exists
word cpop-pack
    with wa wn in
        wa @ wn @ "pack name" cpop-pack-name
        dup lang-find
        dup 0 == if
            drop
            ct-tb-n @
            with nm s in
                wa @ wn @ tb-append ": unknown language pack '" tb-append nm @ str-text tb-append "'" tb-append
                s @ tb-take str-text rw-error
            end
        end
        nip
    end
end

word b-lang-create
    "ct-lang-create" "pack name" cpop-pack-name
    dup lang-find if
        drop 0 cpush-int ret
    end
    lp-n @ 48 * lp-tab +
    with nm p in
        lp-n lp-n @ 1 + !
        p @ nm @ ! p @ 8 + 0 ! p @ 16 + map-make ! p @ 24 + list-make ! p @ 32 + list-make !
        p @ 40 + 0 !
        1 cpush-int
    end
end

# pack --: its definitions seen or not, as it is active or not
word lang-show
    24 + @ 0
    with l i in
        while i @ l @ @ < do
            l @ i @ list-at 8 + @ str-text reselect
            i i @ 1 + !
        end
    end
end

# wa wn flag --
word b-lang-set-active
    rw-init
    with wa wn on in
        wa @ wn @ cpop-pack
        with p in
            p @ 8 + @ on @ == if
                0 cpush-int ret
            end
            rw-changed
            p @ 8 + on @ !
            p @ lang-show
            1 cpush-int
        end
    end
end

# wa wn macro --: ct-lang-register-word / -macro: the pack owns the
# definition seen of the name
word b-lang-adopt
    rw-init
    with wa wn mac in
        wa @ wn @ "resource name" cpop-pack-name wa @ wn @ cpop-pack
        with nm p in
            nm @ str-text find-name
            with e in
                e @ 0 == if
                    0 cpush-int ret
                end
                e @ 32 + @ 5 == e @ 112 + @ 2 band 0 != or mac @ != if
                    0 cpush-int ret
                end
                e @ own-of @ if
                    0 cpush-int ret
                end
                rw-changed
                nm @ str-text p @ owned-entry
                dup if
                    own-of -1 !
                else
                    drop
                end
                e @ own-of p @ !
                p @ 24 + @ nm @ str-text list-index-text 0 < if
                    p @ 24 + @ 1 nm @ list-push
                    p @ 32 + @ 0 mac @ list-push
                end
                p @ 8 + @ not if
                    nm @ str-text reselect
                end
                1 cpush-int
            end
        end
    end
end

# list addr n -- i|-1: the string's index in a list of strings
word list-index-text
    0
    with l a n i in
        while i @ l @ @ < do
            l @ i @ list-at 8 + @ str-text a @ n @ s= if
                i @ ret
            end
            i i @ 1 + !
        end
        -1
    end
end

word b-hook-add
    rw-init
    "ct-lang-add-token-hook" "handler name" cpop-pack-name "ct-lang-add-token-hook" cpop-pack
    hk-n @ 48 * hk-tab +
    with h p k in
        rw-changed
        hk-n hk-n @ 1 + !
        hk-next hk-next @ 1 + !
        k @ hk-next @ ! k @ 8 + p @ ! k @ 16 + h @ ! k @ 24 + 0 ! k @ 32 + 1 ! k @ 40 + 0 !
        10 hk-next @ cpush
    end
end

# id -- hook|0
word hook-by-id
    0
    with id i in
        while i @ hk-n @ < do
            i @ 48 * hk-tab +
            with k in
                k @ @ id @ == k @ 40 + @ 0 == and k @ 8 + @ 40 + @ 0 == and if
                    k @ ret
                end
            end
            i i @ 1 + !
        end
        0
    end
end

# wa wn -- hook|0
word cpop-hook
    cpop
    with wa wn k v in
        k @ 10 != if
            ct-tb-n @
            with s in
                wa @ wn @ tb-append " expects a TokenHookHandle" tb-append
                s @ tb-take str-text rw-error
            end
        end
        v @ hook-by-id
    end
end

word b-hook-remove
    rw-init
    "ct-lang-remove-token-hook" cpop-hook
    dup 0 == if
        drop 0 cpush-int ret
    end
    rw-changed
    40 + 1 !
    1 cpush-int
end

# addr n --: ct-lang-set-token-hook-<prop>
word b-hook-set
    rw-init
    with pa pn in
        cpop
        pa @ pn @ "priority" s= if
            "ct-lang-set-token-hook-priority"
        else
            "ct-lang-set-token-hook-enabled"
        end
        cpop-hook
        with vk vv k in
            vk @ 0 != if
                pa @ pn @ "priority" s= if
                    "ct-lang-set-token-hook-priority: priority must be an integer" rw-error
                end
                "ct-lang-set-token-hook-enabled: enabled must be an integer or boolean" rw-error
            end
            k @ if
                rw-changed
                pa @ pn @ "priority" s= if
                    k @ 24 + vv @ !
                else
                    k @ 32 + vv @ 0 != !
                end
            end
            k @ 0 != cpush-int
        end
    end
end

# -- flag: a token hook would run
word hooks-live?
    tok-hook @ if
        1 ret
    end
    0
    with i in
        while i @ hk-n @ < do
            i @ 48 * hk-tab +
            with k in
                k @ 40 + @ 0 == k @ 32 + @ and if
                    k @ 8 + @ pack-active? if
                        1 ret
                    end
                end
            end
            i i @ 1 + !
        end
    end
    0
end

# a b -- flag: hook a runs before hook b
word hook-before?
    with a b in
        a @ 24 + @ b @ 24 + @ != if
            a @ 24 + @ b @ 24 + @ > ret
        end
        a @ @ b @ @ >
    end
end

# name-rec -- flag: the hook (a word's name) run on the parser's token
# (a quotation's: its backtick, as l2c reads it); true: it took the token
word hook-call
    ct-floor @ ct-sp @ ct-eb-base @ ct-args @ emit-direct @ tok @ tok-len @ tok-line @
    with h ofl osp oeb oargs odir ot otl otline in
        h @ str-text find-name
        dup 0 == if
            drop
            ct-tb-n @
            with s in
                "[token-hook-handler-invalid] token hook '" tb-append h @ str-text tb-append
                "' is not defined (on token '" tb-append tok @ tok-len @ tb-append "')" tb-append
                s @ tb-take str-text rw-error
            end
        end
        with e in
            emit-direct 1 !
            ct-floor ct-sp @ !
            ct-args 0 !
            ct-eb-base ct-eb-n @ !
            tok @ c@ '`' == if
                tok-len 1 !
            end
            3 tok-value cpush
            tok-len otl @ !
            e @ ct-call
            ct-sp @ ct-floor @ 16 + != if
                ct-tb-n @
                with s in
                    "[token-hook-handler-invalid] token hook '" tb-append h @ str-text tb-append
                    "' must have the stack effect [* | token] -> [* | handled?]" tb-append
                    s @ tb-take str-text rw-error
                end
            end
            cpop nip 0 !=
            ct-eb-base @ ct-flush
            ct-sp osp @ ! ct-floor ofl @ ! ct-args oargs @ ! ct-eb-base oeb @ !
            emit-direct odir @ !
            # (the token stays the parser's, when the hook read on)
            tok ot @ ! tok-len otl @ ! tok-line otline @ !
            with took in
                took @ tok @ c@ '`' == and tok-len @ 1 > and if
                    "l2s does not take a token hook that takes a quotation's backtick" rw-error
                end
                took @
            end
        end
    end
end

# -- flag: the active packs' hooks run on the parser's token; true: one
# took it
word run-hooks
    hk-sp @ 0
    with base n in
        base @ 0 == if
            base hk-run !
        end
        0
        with i in
            while i @ hk-n @ < do
                i @ 48 * hk-tab +
                with k in
                    k @ 40 + @ 0 == k @ 32 + @ and if
                        k @ 8 + @ pack-active? if
                            n @
                            with j in
                                while j @ 0 > if k @ base @ j @ 1 - 8 * + @ hook-before? else 0 end do
                                    base @ j @ 8 * + base @ j @ 1 - 8 * + @ !
                                    j j @ 1 - !
                                end
                                base @ j @ 8 * + k @ !
                            end
                            n n @ 1 + !
                        end
                    end
                end
                i i @ 1 + !
            end
        end
        # (the handlers are taken now: hooks may change the packs)
        0
        with i in
            while i @ n @ < do
                base @ i @ 8 * + dup @ 16 + @ !
                i i @ 1 + !
            end
        end
        hk-sp base @ n @ 8 * + !
        0
        with i in
            while i @ n @ < do
                base @ i @ 8 * + @ hook-call if
                    hk-sp base @ !
                    1 ret
                end
                i i @ 1 + !
            end
        end
        hk-sp base @ !
        0
    end
end

# flag --: ct-lang-list / -list-active
word b-lang-list
    list-make 0
    with act l i in
        while i @ lp-n @ < do
            i @ 48 * lp-tab +
            with p in
                p @ 40 + @ 0 == act @ 0 == p @ 8 + @ or and if
                    l @ p @ @ sorted-insert
                end
            end
            i i @ 1 + !
        end
        2 l @ cpush
    end
end

# kind payload -- flag: nil, an integer, a string, a list of these or a
# map of strings to these
word portable?
    with k v in
        k @ 7 == k @ 0 == or k @ 1 == or if
            1 ret
        end
        k @ 2 == if
            0
            with i in
                while i @ v @ @ < do
                    v @ i @ list-at val@ portable? not if
                        0 ret
                    end
                    i i @ 1 + !
                end
            end
            1 ret
        end
        k @ 8 == if
            v @ @ v @ 8 + @ 0
            with ks vs i in
                while i @ ks @ @ < do
                    ks @ i @ list-at @ 1 != if
                        0 ret
                    end
                    vs @ i @ list-at val@ portable? not if
                        0 ret
                    end
                    i i @ 1 + !
                end
            end
            1 ret
        end
        0
    end
end

word b-lang-set-meta
    cpop "ct-lang-set-meta" cpop-pack
    with k v p in
        k @ 7 == if
            p @ 16 + map-make !
        else
            k @ 8 == if
                k @ v @ portable?
            else
                0
            end
            not if
                "ct-lang-set-meta: metadata must be a string-keyed map of portable CT data, or nil" rw-error
            end
            p @ 16 + k @ v @ deep-copy nip !
        end
        1 cpush-int
    end
end

word b-lang-get-meta
    "ct-lang-get-meta" "pack name" cpop-pack-name lang-find
    dup 0 == if
        drop 7 0 cpush 0 cpush-int ret
    end
    16 + @ 8 swap deep-copy cpush 1 cpush-int
end

word b-lang-status
    "ct-lang-status" "pack name" cpop-pack-name lang-find
    dup 0 == if
        drop 7 0 cpush 0 cpush-int ret
    end
    map-make list-make hk-sp @ 0
    with p m hl base n in
        base @ 0 == if
            base hk-run !
        end
        0
        with i in
            while i @ hk-n @ < do
                i @ 48 * hk-tab +
                with k in
                    k @ 40 + @ 0 == k @ 8 + @ p @ == and if
                        n @
                        with j in
                            while j @ 0 > if k @ base @ j @ 1 - 8 * + @ hook-before? else 0 end do
                                base @ j @ 8 * + base @ j @ 1 - 8 * + @ !
                                j j @ 1 - !
                            end
                            base @ j @ 8 * + k @ !
                        end
                        n n @ 1 + !
                    end
                end
                i i @ 1 + !
            end
        end
        0
        with i in
            while i @ n @ < do
                base @ i @ 8 * + @ map-make
                with k h in
                    h @ "handle" 10 k @ @ map-sput
                    h @ "handler" 1 k @ 16 + @ map-sput
                    h @ "priority" 0 k @ 24 + @ map-sput
                    h @ "enabled?" 0 k @ 32 + @ map-sput
                    h @ "active?" 0 k @ 32 + @ p @ 8 + @ and 0 != map-sput
                    hl @ 8 h @ list-push
                end
                i i @ 1 + !
            end
        end
        list-make list-make 0
        with ws ms i in
            while i @ p @ 24 + @ @ < do
                p @ 32 + @ i @ list-at 8 + @ if ms else ws end @
                1 p @ 24 + @ i @ list-at 8 + @ list-push
                i i @ 1 + !
            end
            m @ "name" 1 p @ @ map-sput
            m @ "active" 0 p @ 8 + @ map-sput
            m @ "metadata" 8 p @ 16 + @ deep-copy map-sput
            m @ "token_hooks" 2 hl @ map-sput
            m @ "words" 2 ws @ map-sput
            m @ "macros" 2 ms @ map-sput
            m @ "reader_rewrites" 2 0 p @ rw-listing map-sput
            m @ "grammar_rewrites" 2 1 p @ rw-listing map-sput
        end
        8 m @ cpush 1 cpush-int
    end
end

word b-res-set-priority
    cpop
    "ct-lang-set-resource-priority" "resource name" cpop-pack-name
    "ct-lang-set-resource-priority" cpop-pack
    with k v nm p in
        k @ 0 != if
            "ct-lang-set-resource-priority: priority must be an integer" rw-error
        end
        nm @ str-text p @ owned-entry
        with e in
            e @ 0 == if
                0 cpush-int ret
            end
            rw-changed
            e @ 72 + v @ !
            nm @ str-text reselect
            1 cpush-int
        end
    end
end

word b-res-get-priority
    "ct-lang-get-resource-priority" "resource name" cpop-pack-name
    "ct-lang-get-resource-priority" cpop-pack
    with nm p in
        nm @ str-text p @ owned-entry
        dup 0 == if
            drop 7 0 cpush 0 cpush-int ret
        end
        72 + @ cpush-int 1 cpush-int
    end
end

# pack i --: the pack's resource i given up
word lang-drop-owned
    with p i in
        p @ 24 + @ i @ list-at 8 + @ str-text
        with a n in
            a @ n @ p @ owned-entry
            dup if
                own-of -1 !
            else
                drop
            end
            a @ n @ reselect
        end
        p @ 24 + @ i @ list-delete
        p @ 32 + @ i @ list-delete
    end
end

word b-res-unregister
    rw-init
    "ct-lang-unregister-resource" "resource name" cpop-pack-name
    "ct-lang-unregister-resource" cpop-pack
    with nm p in
        p @ 24 + @ nm @ str-text list-index-text
        with i in
            i @ 0 < if
                0 cpush-int ret
            end
            rw-changed
            p @ i @ lang-drop-owned
            1 cpush-int
        end
    end
end

word b-lang-remove
    rw-init
    "ct-lang-remove" "pack name" cpop-pack-name lang-find
    dup 0 == if
        drop 0 cpush-int ret
    end
    with p in
        rw-changed
        while p @ 24 + @ @ 0 > do
            p @ 0 lang-drop-owned
        end
        0
        with st in
            while st @ 2 < do
                0 0
                with kept i in
                    while i @ st @ rw-n @ < do
                        st @ rw-arr i @ 8 * + @
                        dup 120 + @ p @ != if
                            st @ rw-arr kept @ 8 * + swap !
                            kept kept @ 1 + !
                        else
                            drop
                            rw-total rw-total @ 1 - !
                        end
                        i i @ 1 + !
                    end
                    st @ rw-n kept @ !
                end
                st st @ 1 + !
            end
        end
        p @ 40 + 1 !
        1 cpush-int
    end
end

word b-set-token-hook
    "ct-parser-set-token-hook" "hook name" cpop-pack-name
    with h in
        h @ str-text find-name
        with e in
            e @ 0 == if
                ct-tb-n @
                with s in
                    "[token-hook-handler-invalid] ct-parser-set-token-hook: '" tb-append h @ str-text tb-append
                    "' is not defined; a hook needs a word definition" tb-append
                    s @ tb-take str-text rw-error
                end
            end
            e @ 32 + @ 5 == e @ 112 + @ 2 band 0 != or if
                ct-tb-n @
                with s in
                    "[token-hook-handler-invalid] ct-parser-set-token-hook: '" tb-append h @ str-text tb-append
                    "' is a macro, not an ordinary word" tb-append
                    s @ tb-take str-text rw-error
                end
            end
        end
        rw-changed
        tok-hook h @ !
    end
end

# ---- Running compiled code

# code fp ip --: the operations from ip on, until a return
word ct-run
    with cd fp ip in
        begin
            cd @ 16 + ip @ 16 * + val@
            ip ip @ 1 + !
            with op arg in
                op @ match
                    [1] => arg @ cpush-int
                    [2] => arg @ val@ cpush
                    [3] =>
                        ct-op-loc @
                        with ol in
                            ct-op-loc arg @ 32 shr !
                            arg @ 0xffffffff band ct-call
                            ct-op-loc ol @ !
                        end
                    [4] => arg @ 0xffff band arg @ 16 shr builtin-at
                    [5] => ip arg @ !
                    [6] => cpop-flag not if ip arg @ ! end
                    [7] => ret
                    [8] => fp @ arg @ ct-with-op
                    [9] => 6 fp @ arg @ 16 * + cpush
                    [10] => ct-args @ arg @ 16 * + val@ cpush
                    [11] => cd @ fp @ ip @ arg @ ct-quote-run ip ip @ arg @ + !
                    [15] => ret
                    [16] => cpop-int dup 0 <= if drop ip arg @ ! else dup 0 swap rpush ct-rp @ 16 - for-count swap 1 + ! end
                    [17] => ct-for-next if ip arg @ ! end
                    [18] => arg @ m-try not if ip arg @ 16 + @ ! end
                    [19] => cpop-flag not if m-leave ip arg @ 16 + @ ! end
                    [20] => save-top 8 + lex-load
                    [21] => m-leave
                    [22] => ct-op-loc arg @ ! m-fail
                    [23] => m-default
                    [24] => arg @ bind-value cpush
                    [25] => arg @ ct-call-or-builtin
                    [26] => arg @ ct-late
                    [_] => "compile-time code: a bad operation" fail-tok
                end
            end
        again
    end
end

# fp arg --: values into the locals
word ct-with-op
    with fp arg in
        arg @ 0xffff band for
            fp @ arg @ 16 shr r@ 1 - + 16 * + cpop val!
        end
    end
end

# -- flag: for's count, one less; whether turns are left (else it is
# dropped)
word ct-for-next
    ct-rp @ 8 - dup @ 1 -
    dup 0 > if
        ! 1
    else
        drop drop ct-rp ct-rp @ 16 - ! 0
    end
end

# code fp ip n --: a quotation's parts: its Syntax
word ct-quote-run
    ct-tb-n @
    with cd fp ip n ts in
        n @ for
            cd @ 16 + ip @ n @ + r@ - 16 * + val@
            with sk sa in
                sk @ 12 == if
                    sa @ str-text tb-append
                end
                sk @ 13 == if
                    ct-args @ sa @ 16 * + val@ ct-render
                end
                sk @ 14 == if
                    ct-sp @
                    with d0 in
                        cd @ fp @ sa @ 0xffffffff band ct-run
                        ct-sp @ d0 @ - 16 /
                        dup 0 != over 1 != and ct-sp @ ct-floor @ == or if
                            sa @ 32 shr splice-error
                        end
                        drop
                    end
                    cpop ct-render
                end
                sk @ 16 == if
                    sa @ splice-value ct-render
                end
                sk @ 17 == if
                    sa @ rep-render
                end
            end
        end
        4 ts @ tb-take cpush
    end
end

# ---- :asm words at compile time ----------------------------------------
#
# Their bodies are assembled by nasm (-f bin) at fixed addresses: the code
# from 0x60000000, the labels of the output's data and bss (and of l2c's
# runtime: dstack, rstack, print_buf, persistent, ...) from 0x61000000,
# where they keep their values from one call to the next.

inline word asm-code-base 0x60000000 end
inline word asm-code-size 0x1000000 end
inline word asm-data-base 0x61000000 end
inline word asm-data-size 0x10000000 end

# addr n sa sn -- flag: the text has sa sn in it
word has-text?
    with a n sa sn in
        n @ sn @ - 1 + 0 max for
            a @ n @ sn @ - 1 + r@ - + sn @ sa @ sn @ s= if
                1 ret
            end
        end
        0
    end
end

# addr n -- addr': the text copied to addr, a 0 after it
word cmd-str
    with d a n in
        a @ d @ n @ copy-bytes
        d @ n @ + 0 c!
        d @ n @ + 1 +
    end
end

# addr n -- status: the command run by /bin/sh -c (its exit status)
word sh-run
    asm-cmd
    with a n p in
        p @ a @ n @ cmd-str
        dup "/bin/sh" cmd-str
        dup "sh" cmd-str
        dup "-c" cmd-str
        7 + -8 band
        with path sh0 c0 args in
            args @ sh0 @ !
            args @ 8 + c0 @ !
            args @ 16 + p @ !
            args @ 24 + 0 !
            0 57 syscall
            dup 0 == if
                drop
                path @ args @ argv argc 1 + 8 * + 3 59 syscall drop
                127 1 60 syscall
            end
            with pid in
                pid @ 0 < if
                    -1 ret
                end
                args @ 32 + dup 0 !
                pid @ swap 0 0 4 61 syscall drop
                args @ 32 + @ 0xffff band
            end
        end
    end
end

# n -- addr n: a temporary file's path, ending ".s" (n 0) or ".bin" (1)
word asm-tmp
    asm-cmd 0x40000 +
    with k p in
        p @ "/tmp/l2s-ct-" cmd-str 1 -
        ct-tb-n @
        with q s in
            0 39 syscall tb-dec
            k @ if ".bin" else ".s" end tb-append
            q @ ct-tb s @ + ct-tb-n @ s @ - cmd-str drop
            ct-tb-n s @ !
        end
        0
        with m in
            while p @ m @ + c@ 0 != do
                m m @ 1 + !
            end
            p @ m @
        end
    end
end

# addr n --: the text as nasm's input, assembled to the .bin file
# -- flag: assembled
word asm-nasm
    with a n in
        0 asm-tmp drop 0x241 0x180 sys-open
        dup 0 < if
            drop 0 ret
        end
        with fd in
            a @ n @
            with b m in
                while m @ 0 > do
                    fd @ b @ m @ sys-write
                    dup 0 <= if
                        drop fd @ sys-close drop 0 ret
                    end
                    with w in
                        b b @ w @ + ! m m @ w @ - !
                    end
                end
            end
            fd @ sys-close drop
        end
        ct-tb-n @
        with s in
            "nasm -f bin -w-all -o '" tb-append 1 asm-tmp tb-append "' '" tb-append
            0 asm-tmp tb-append "' >/dev/null 2>&1" tb-append
            ct-tb s @ + ct-tb-n @ s @ - sh-run
            ct-tb-n s @ !
        end
        0 asm-tmp drop 1 87 syscall drop
        0 ==
    end
end

# addr cap -- n: the .bin file read to addr (n -1: it cannot be read, or
# it is not less than cap)
word asm-read
    with d room in
        1 asm-tmp drop 0 0 sys-open
        dup 0 < if
            drop -1 ret
        end
        0
        with fd got in
            begin
                fd @ d @ got @ + room @ got @ - sys-read
                dup 0 <= if
                    drop break
                end
                got got @ rot + !
                got @ room @ >= if
                    break
                end
            again
            fd @ sys-close drop
            1 asm-tmp drop 1 87 syscall drop
            got @ room @ >= if
                -1 ret
            end
            got @
        end
    end
end

# addr n -- address: a label placed (0: none)
word sym-find
    with a n in
        nsyms @ for
            asm-syms nsyms @ r@ - 16 * +
            dup @ str-text a @ n @ s= if
                8 + @ ret
            end
            drop
        end
        0
    end
end

# addr n address --: a label placed (again: its new place)
word sym-add
    with a n v in
        nsyms @ for
            asm-syms nsyms @ r@ - 16 * +
            dup @ str-text a @ n @ s= if
                8 + v @ ! ret
            end
            drop
        end
        asm-syms nsyms @ 16 * +
        dup a @ n @ ct-str !
        8 + v @ !
        nsyms nsyms @ 1 + !
    end
end

# addr n -- la ln: the label a line of data starts with (ln 0: none)
word line-label
    with a n in
        0
        with i in
            while i @ n @ < if a @ i @ + c@ dup ' ' == swap '\t' == or else 0 end do
                i i @ 1 + !
            end
            i @
            with st in
                while i @ n @ < if
                    a @ i @ + c@
                    dup c-alpha? over c-digit? or over '_' == or over '.' == or over '$' == or swap '?' == or
                else 0 end do
                    i i @ 1 + !
                end
                i @ st @ - 0 > i @ n @ < and if
                    a @ i @ + c@ ':' == a @ st @ + c@ dup '.' != swap c-digit? not and and if
                        a @ st @ + i @ st @ - ret
                    end
                end
                0 0
            end
        end
    end
end

# addr n -- flag: a line of data nasm's flat output does not take
word line-skip?
    with a n in
        while n @ 0 > if a @ c@ dup ' ' == swap '\t' == or else 0 end do
            a a @ 1 + ! n n @ 1 - !
        end
        n @ 7 >= if
            a @ 7 "global " s= a @ 7 "extern " s= or if
                1 ret
            end
        end
        n @ 8 >= if
            a @ 8 "section " s= ret
        end
        0
    end
end

# start end --: the lines of text from start to end, in the batch made in
# the text buffer, their labels after the batch's (in asm-scr: count, then
# address and length each)
word batch-lines
    with p e in
        while p @ e @ < do
            p @
            with q in
                while q @ e @ < if q @ c@ '\n' != else 0 end do
                    q q @ 1 + !
                end
                p @ q @ p @ -
                with la ln in
                    la @ ln @ line-skip? not if
                        la @ ln @ line-label
                        with xa xn in
                            xn @ if
                                asm-scr dup @ 16 * 8 + +
                                dup xa @ ! 8 + xn @ !
                                asm-scr asm-scr @ 1 + !
                            end
                        end
                        la @ ln @ tb-append '\n' tb-byte
                    end
                end
                p q @ 1 + !
            end
        end
    end
end

# start end --: the lines of text from start to end but extern lines
word batch-text
    with p e in
        while p @ e @ < do
            p @
            with q in
                while q @ e @ < if q @ c@ '\n' != else 0 end do
                    q q @ 1 + !
                end
                p @ q @ p @ - line-extern? not if
                    p @ q @ p @ - tb-append '\n' tb-byte
                end
                p q @ 1 + !
            end
        end
    end
end

# addr n -- flag: an extern line
word line-extern?
    with a n in
        while n @ 0 > if a @ c@ dup ' ' == swap '\t' == or else 0 end do
            a a @ 1 + ! n n @ 1 - !
        end
        n @ 7 >= if
            a @ 7 "extern " s= ret
        end
        0
    end
end

# skip-batch --: "NAME equ ADDRESS" for each label placed (not those the
# batch places again, when skip-batch)
word put-equs
    with sb in
        nsyms @ for
            asm-syms nsyms @ r@ - 16 * +
            with y in
                0
                sb @ if
                    asm-scr @ for
                        asm-scr asm-scr @ r@ - 16 * 8 + +
                        dup @ swap 8 + @ y @ @ str-text s= or
                    end
                end
                not if
                    y @ @ str-text tb-append " equ " tb-append y @ 8 + @ tb-dec '\n' tb-byte
                end
            end
        end
    end
end

# --: the output's data and bss lines not placed yet, placed in
# compile-time memory (all of them again when compile-time code has
# replaced or cleared them since)
word asm-place
    out-gen @ placed-gen @ != if
        data-done 0 ! bss-done 0 ! placed-gen out-gen @ !
        # (code made before has the old places)
        njit 0 !
    end
    ct-data-n @ data-done @ > ct-bss-n @ bss-done @ > or not if
        ret
    end
    ct-tb-n @
    with s in
        asm-scr 0 !
        "bits 64\norg " tb-append data-next @ tb-dec '\n' tb-byte
        ct-tb-n @
        with lines in
            ct-data data-done @ + ct-data ct-data-n @ + batch-lines
            ct-bss bss-done @ + ct-bss ct-bss-n @ + batch-lines
            "align 8\n" tb-append
            asm-scr @ for
                "dq " tb-append asm-scr asm-scr @ r@ - 16 * 8 + + dup @ swap 8 + @ tb-append '\n' tb-byte
            end
            # (the labels placed before, the lines' own not)
            ct-tb lines @ + ct-tb-n @ lines @ - ct-str
            ct-tb-n lines @ !
            1 put-equs
            str-text tb-append
        end
        ct-tb s @ + ct-tb-n @ s @ - asm-nasm not if
            "the compile-time output's data or bss cannot be assembled by nasm" fail-tok
        end
        ct-tb-n s @ !
        data-next @ asm-data-base asm-data-size + data-next @ - asm-read
        dup 0 < if
            "out of memory for the compile-time output's data and bss" fail-tok
        end
        with len in
            asm-scr @ for
                asm-scr asm-scr @ r@ - 16 * 8 + + dup @ swap 8 + @
                data-next @ len @ + asm-scr @ 8 * - asm-scr @ r@ - 8 * + @
                sym-add
            end
            data-next data-next @ len @ + 15 + -16 band !
        end
        data-done ct-data-n @ ! bss-done ct-bss-n @ !
    end
end

# --: the memory mapped and l2c's runtime labels placed (once)
word asm-init
    asm-ready @ if
        ret
    end
    asm-ready 1 !
    # (in the memfd, for the helper calling C functions, when it can be)
    mem-fd @ 0 >= if
        asm-code-base asm-code-size 7 0x100001 mem-fd @ 0x40000000 sys-mmap asm-code-base !=
        asm-data-base asm-data-size 3 0x100001 mem-fd @ 0x41000000 sys-mmap asm-data-base != or if
            asm-code-base asm-code-size 2 11 syscall drop
            asm-data-base asm-data-size 2 11 syscall drop
            mem-fd -1 !
        end
    end
    mem-fd @ 0 < if
        asm-code-base asm-code-size 7 0x104022 -1 0 sys-mmap asm-code-base !=
        asm-data-base asm-data-size 3 0x104022 -1 0 sys-mmap asm-data-base != or if
            "cannot map memory for :asm words at compile time" fail-tok
        end
    end
    code-next asm-code-base !
    data-next asm-data-base !
    # (what compile-time code writes to stdout goes to stderr: stdout is
    # the assembly's, unless none is written)
    asm-out @ if 1 1 32 syscall else -1 end
    dup 0 >= if
        out-fd swap !
        2 1 2 33 syscall drop
    else
        drop
    end
    # (the runtime's labels, in fresh memory: zeros)
    data-next @
    with d in
        "dstack" d @ sym-add
        "dstack_top" d @ 524288 + sym-add
        "rstack" d @ 524288 + sym-add
        "rstack_top" d @ 1048576 + sym-add
        "print_buf" d @ 1048576 + sym-add
        "print_buf_end" d @ 1048704 + sym-add
        "persistent" d @ 1048704 + sym-add
        "persistent_end" d @ 1048768 + sym-add
        "list_capture_sp" d @ 1048768 + sym-add
        "list_capture_tmp" d @ 1048776 + sym-add
        "list_capture_stack" d @ 1048784 + sym-add
        "sys_argc" d @ 1056976 + sym-add
        "sys_argv" d @ 1056984 + sym-add
        "l2_c_stacks" d @ 1056992 + sym-add
        data-next d @ 1057008 + !
    end
end

# entry -- code: the :asm word's code (made once; 0: it cannot run here)
word asm-code
    with e in
        njit @ for
            asm-jit njit @ r@ - 16 * +
            dup @ e @ == if
                8 + @ ret
            end
            drop
        end
        e @ 120 + @ str-text
        with a n in
            a @ n @ "section " has-text? a @ n @ "[abs " has-text? or if
                0 ret
            end
            ct-tb-n @
            with s in
                "bits 64\norg " tb-append code-next @ tb-dec '\n' tb-byte
                0 put-equs
                "__l2s_word:\n" tb-append
                # (its extern lines left out: the labels are placed)
                a @ a @ n @ + batch-text
                "\n    ret\n" tb-append
                ct-tb s @ + ct-tb-n @ s @ - asm-nasm
                ct-tb-n s @ !
                not if
                    0 ret
                end
            end
        end
        code-next @ asm-code-base asm-code-size + code-next @ - asm-read
        dup 0 < if
            drop 0 ret
        end
        code-next @
        with len c in
            code-next c @ len @ + 15 + -16 band !
            asm-jit njit @ 16 * + dup e @ ! 8 + c @ !
            njit njit @ 1 + !
            c @
        end
    end
end

# vcell k top snap cells -- flag: the cells of value k are as they were
word cells-same?
    with vc k top snap ncell in
        vc @ k @ 8 * + @
        with c in
            while c @ vc @ k @ 1 + 8 * + @ < do
                top @ c @ 1 + 8 * - @ snap @ ncell @ 1 - c @ - 8 * + @ != if
                    0 ret
                end
                c c @ 1 + !
            end
        end
        1
    end
end

# entry --: the :asm word run on the compile-time stack's values, as runtime
# cells (an integer, a string's address and length, nil 0, another value a
# handle), read back as l2c reads them: the values below whose cells are as
# they were keep their kinds, the cells from there up are integers or the
# values their handles stand for
word asm-run
    with e in
        asm-init asm-place
        e @ asm-code
        dup 0 == if
            "cannot run at compile time" e @ @ e @ 8 + @ file @ tok-line @ fail-at
        end
        "dstack" sym-find "dstack_top" sym-find "rstack_top" sym-find
        ct-sp @ ct-floor @ - 16 /
        asm-scr asm-scr 0x40000 +
        with fn lo top rtop values vcell snap in
            values @ 16000 > if
                "too many values on the compile-time stack for an :asm word" fail-tok
            end
            top @ 0
            with sp i in
                while i @ values @ < do
                    vcell @ i @ 8 * + top @ sp @ - 8 / !
                    ct-floor @ i @ 16 * + val@
                    with k v in
                        k @ 1 == if
                            sp sp @ 16 - !
                            sp @ 8 + v @ 8 + !
                            sp @ v @ @ !
                        else
                            sp sp @ 8 - !
                            k @ 0 == if
                                sp @ v @ !
                            else
                                k @ 7 == if
                                    sp @ 0 !
                                else
                                    sp @ 0x4c32 48 shl k @ 32 shl bor v @ bor !
                                end
                            end
                        end
                    end
                    i i @ 1 + !
                end
                vcell @ values @ 8 * + top @ sp @ - 8 / !
                top @ sp @ - 8 /
                with ncell in
                    sp @ snap @ ncell @ 8 * copy-bytes
                    fn @ sp @ rtop @ native-run
                    dup top @ > over lo @ < or if
                        "an :asm word at compile time left its data stack" e @ @ e @ 8 + @ file @ tok-line @ fail-at
                    end
                    top @ swap - 8 / 0
                    with len keep in
                        while
                            keep @ values @ < if vcell @ keep @ 1 + 8 * + @ len @ <= else 0 end
                            if vcell @ keep @ top @ snap @ ncell @ cells-same? else 0 end
                        do
                            keep keep @ 1 + !
                        end
                        ct-sp ct-floor @ keep @ 16 * + !
                        vcell @ keep @ 8 * + @
                        with c in
                            while c @ len @ < do
                                top @ c @ 1 + 8 * - @
                                dup 48 shr 0x4c32 == if
                                    dup 32 shr 0xffff band swap 0xffffffff band cpush
                                else
                                    cpush-int
                                end
                                c c @ 1 + !
                            end
                        end
                    end
                end
            end
        end
    end
end

# --: a fault (a bad address, the native stack overflowing) in compile-time
# code reported as an error, as l2c reports it
word on-fault
    ct-calls @ 0 > if
        # (with no place, as l2c's signal handler reports it: as text, the
        # records kept dropped)
        opt-dfmt @ if opt-dfmt 0 ! dg-n 0 ! end
        dg-noctx 1 ! dg-nostack 1 ! dg-col 1 ! dg-len 1 ! dg-line 0 !
        "[ct-memory-fault] compile-time code read or wrote memory it may not use (a bad address, or a native stack overflow)"
        0 0 0 0 fail-at
    end
    2 "l2s: internal error: a memory fault\n" sys-write drop
    2 exit
end

# --: on-fault run on a fault, on a stack of its own
word fault-init
    fault-word &on-fault !
    asm-scr
    with a in
        a @ fault-stack ! a @ 8 + 0 ! a @ 16 + 0x10000 !
        a @ 0 2 131 syscall drop
        # (SA_ONSTACK, SA_RESTORER: the handler does not return)
        a @ &fault-entry ! a @ 8 + 0x0c000000 ! a @ 16 + &fault-entry ! a @ 24 + 0 !
        11 a @ 0 8 4 13 syscall drop
        7 a @ 0 8 4 13 syscall drop
    end
end

# ---- repr: a value as compact JSON (map keys sorted), as l2c's ----------

# n --: n as 4 hexadecimal digits
word tb-hex4
    4 for
        dup r@ 1 - 4 * shr 15 band
        dup 10 < if
            '0' +
        else
            87 +
        end
        tb-byte
    end
    drop
end

# c --: a byte below 128 of a JSON string
word tb-json-byte
    with c in
        c @ '"' == if
            "\\\"" tb-append ret
        end
        c @ '\\' == if
            "\\\\" tb-append ret
        end
        c @ '\n' == if
            "\\n" tb-append ret
        end
        c @ '\r' == if
            "\\r" tb-append ret
        end
        c @ '\t' == if
            "\\t" tb-append ret
        end
        c @ 8 == if
            "\\b" tb-append ret
        end
        c @ 12 == if
            "\\f" tb-append ret
        end
        c @ 32 < if
            "\\u" tb-append c @ tb-hex4 ret
        end
        c @ tb-byte
    end
end

# addr n --: the text as a JSON string (other characters than ASCII as
# \uXXXX, in two halves past U+FFFF)
word tb-json
    with a n in
        '"' tb-byte
        0
        with i in
            while i @ n @ < do
                a @ i @ + c@
                dup 0x80 < if
                    tb-json-byte
                    i i @ 1 + !
                else
                    # (its code point: the lead byte's bits, six of each next)
                    dup 0xe0 < if
                        31 band 2
                    else
                        dup 0xf0 < if
                            15 band 3
                        else
                            7 band 4
                        end
                    end
                    1
                    with cp len j in
                        while j @ len @ < if i @ j @ + n @ < else 0 end do
                            cp cp @ 6 shl a @ i @ j @ + + c@ 63 band bor !
                            j j @ 1 + !
                        end
                        cp @ 0x10000 >= if
                            cp cp @ 0x10000 - !
                            "\\u" tb-append cp @ 10 shr 0xd800 + tb-hex4
                            "\\u" tb-append cp @ 1023 band 0xdc00 + tb-hex4
                        else
                            "\\u" tb-append cp @ tb-hex4
                        end
                        i i @ j @ + !
                    end
                end
            end
        end
        '"' tb-byte
    end
end

# addr n --: the text, made in the text buffer, as a JSON string
word tb-json-made
    with s in
        s @ tb-take str-text tb-json
    end
end

# kind payload -- rec: a map key's text (as Python's str shows it)
word key-text
    with k v in
        k @ 1 == if
            v @ ret
        end
        ct-tb-n @
        with s in
            k @ 0 == if
                v @ tb-dec
            else
                "None" tb-append
            end
            s @ tb-take
        end
    end
end

# kind payload --
word repr-value
    with k v in
        k @ 7 == if
            "null" tb-append ret
        end
        k @ 0 == if
            v @ tb-dec ret
        end
        k @ 1 == if
            v @ str-text tb-json ret
        end
        k @ 3 == if
            v @ @ str-text tb-json ret
        end
        k @ 4 == if
            ct-tb-n @ '`' tb-byte v @ str-text tb-append '`' tb-byte tb-json-made ret
        end
        k @ 9 == k @ 10 == or if
            ct-tb-n @
            k @ 9 == if "<RewriteHandle " else "<TokenHookHandle " end tb-append
            v @ tb-dec '>' tb-byte tb-json-made ret
        end
        k @ 11 == if
            ct-tb-n @ "<DefinitionHandle " tb-append v @ def-handle-id tb-dec '>' tb-byte tb-json-made ret
        end
        k @ 2 == if
            '[' tb-byte
            0
            with i in
                while i @ v @ @ < do
                    i @ if
                        ',' tb-byte
                    end
                    v @ i @ list-at val@ repr-value
                    i i @ 1 + !
                end
            end
            ']' tb-byte ret
        end
        k @ 8 == if
            v @ @ @ dup 16 * ct-alloc 0
            with n ord i in
                # (the keys' texts and indexes, sorted by text)
                while i @ n @ < do
                    v @ @ i @ list-at val@ key-text
                    i @
                    with kt ki in
                        i @
                        with j in
                            while j @ 0 > if ord @ j @ 1 - 16 * + @ str-text kt @ str-text text< not else 0 end do
                                ord @ j @ 16 * + ord @ j @ 1 - 16 * + move-entry
                                j j @ 1 - !
                            end
                            ord @ j @ 16 * + kt @ !
                            ord @ j @ 16 * + 8 + ki @ !
                        end
                    end
                    i i @ 1 + !
                end
                '{' tb-byte
                i 0 !
                while i @ n @ < do
                    i @ if
                        ',' tb-byte
                    end
                    ord @ i @ 16 * + @ str-text tb-json ':' tb-byte
                    v @ 8 + @ ord @ i @ 16 * + 8 + @ list-at val@ repr-value
                    i i @ 1 + !
                end
                '}' tb-byte
            end
            ret
        end
        "null" tb-append
    end
end

# dst src --: an entry of two cells moved
word move-entry
    with d sc in
        sc @ @ d @ swap !
        sc @ 8 + @ d @ 8 + swap !
    end
end

word b-repr
    ct-tb-n @
    with s in
        cpop repr-value
        1 s @ tb-take cpush
    end
end

# ---- ct-rng-*: Python's Mersenne Twister, as l2c's -------------------------

# a b -- flag: a below b, as unsigned numbers
word u-below
    1 63 shl bxor swap 1 63 shl bxor swap <
end

# s --: the state from one 32-bit number
word rng-genrand
    mt-state swap !
    1
    with i in
        while i @ 624 < do
            mt-state i @ 1 - 8 * + @
            dup 30 shr bxor 1812433253 * i @ + 0xffffffff band
            mt-state i @ 8 * + swap !
            i i @ 1 + !
        end
    end
    rng-index 624 !
end

# key n --: the state from an array of 32-bit numbers
word rng-by-array
    19650218 rng-genrand
    1 0
    with key len i j in
        624 len @ max for
            mt-state i @ 1 - 8 * + @
            dup 30 shr bxor 1664525 * mt-state i @ 8 * + @ bxor
            key @ j @ 8 * + @ + j @ + 0xffffffff band
            mt-state i @ 8 * + swap !
            i i @ 1 + ! j j @ 1 + !
            i @ 624 >= if
                mt-state mt-state 623 8 * + @ ! i 1 !
            end
            j @ len @ >= if
                j 0 !
            end
        end
        623 for
            mt-state i @ 1 - 8 * + @
            dup 30 shr bxor 1566083941 * mt-state i @ 8 * + @ bxor
            i @ - 0xffffffff band
            mt-state i @ 8 * + swap !
            i i @ 1 + !
            i @ 624 >= if
                mt-state mt-state 623 8 * + @ ! i 1 !
            end
        end
        mt-state 0x80000000 !
        rng-index 624 !
    end
end

# seed --: as Python's random.seed(seed) for 0 <= seed < 2**64
word rng-seed
    asm-scr
    with sd key in
        key @ sd @ 0xffffffff band !
        key @ 8 + sd @ 32 shr 0xffffffff band !
        key @ key @ 8 + @ if 2 else 1 end rng-by-array
        rng-ready 1 !
    end
end

# -- n: the next 32 bits
word rng-next
    rng-ready @ not if
        0x1A2B3C4D rng-seed
    end
    rng-index @ 624 >= if
        0
        with i in
            while i @ 624 < do
                mt-state i @ 8 * + @ 0x80000000 band
                mt-state i @ 1 + 624 % 8 * + @ 0x7fffffff band bor
                dup 1 shr swap 1 band if 0x9908b0df else 0 end bxor
                mt-state i @ 397 + 624 % 8 * + @ bxor
                mt-state i @ 8 * + swap !
                i i @ 1 + !
            end
        end
        rng-index 0 !
    end
    mt-state rng-index @ 8 * + @
    rng-index rng-index @ 1 + !
    dup 11 shr bxor
    dup 7 shl 0x9d2c5680 band bxor
    dup 15 shl 0xefc60000 band bxor
    dup 18 shr bxor
    0xffffffff band
end

# k -- n: k random bits (1 <= k <= 64)
word rng-bits
    dup 32 <= if
        rng-next swap 32 swap - shr ret
    end
    rng-next swap rng-next swap 64 swap - shr 32 shl bor
end

# n -- m: a random number below n (unsigned, 1 <= n <= 2**63)
word rng-below
    0 over
    with n k v in
        while v @ 0 != do
            k k @ 1 + ! v v @ 1 shr !
        end
        k @ rng-bits
        begin
            dup n @ u-below if
                ret
            end
            drop k @ rng-bits
        again
    end
end

word b-rng-int
    cpop-int
    dup 0 <= if
        "ct-rng-int: bound must be > 0" fail-tok
    end
    rng-below cpush-int
end

word b-rng-range
    cpop-int cpop-int
    with hi lo in
        lo @ hi @ > if
            "ct-rng-range: lo must be <= hi" fail-tok
        end
        hi @ lo @ - 1 +
        dup 0 == over 1 63 shl swap u-below or if
            "ct-rng-range: the range is wider than 2**63 (not supported by the C compiler)" fail-tok
        end
        rng-below lo @ + cpush-int
    end
end

# ---- Cloning and renaming definitions ---------------------------------------

# entry -- n: a definition's handle's number
word def-handle-id dict - 128 / 1 + end

# entry addr n --: a name for the entry's runtime label, from the end on
word add-alias
    with e a n in
        aliases nalias @ 16 * +
        dup a @ n @ ct-str !
        8 + e @ !
        nalias nalias @ 1 + !
    end
end

# addr n -- entry: the entry, unlinked from its name's chain
word unlink-entry
    with e in
        e @ @ e @ 8 + @ bucket
        with b in
            b @ @ e @ == if
                b @ e @ 64 + @ ! ret
            end
            b @ @
            with p in
                while p @ 0 != do
                    p @ 64 + @ e @ == if
                        p @ 64 + e @ 64 + @ ! ret
                    end
                    p p @ 64 + @ !
                end
            end
        end
    end
end

# entry addr n --: the entry under a new name (at the head of its chain)
word link-entry
    with e a n in
        e @ a @ n @ ct-str str-text drop !
        e @ 8 + n @ !
        a @ n @ bucket
        with b in
            e @ 64 + b @ @ !
            b @ e @ !
        end
    end
end

# ct-definition-clone-by-name [*, name | new-name] -> [*, handle | found]
word b-clone
    cpop-text rot cpop-target
    with na nn e in
        e @ 0 == if
            7 0 cpush 0 cpush-int ret
        end
        nwords @ 128 * dict +
        with c in
            e @ c @ 128 copy-bytes
            nwords nwords @ 1 + !
            c @ na @ nn @ link-entry
            c @ 88 + -1 !
            c @ 80 + 0 !
            c @ 96 + 0 !
            na @ nn @ reselect
            e @ 88 + @ 0 >= if
                e @ na @ nn @ add-alias
            end
            11 c @ cpush 1 cpush-int
        end
    end
end

# ct-definition-rename-by-name [*, name | new-name] -> [* | ok]
word b-rename
    cpop-text rot cpop-target
    with na nn e in
        e @ 0 == if
            0 cpush-int ret
        end
        e @ @ e @ 8 + @
        with oa on in
            e @ unlink-entry
            e @ na @ nn @ link-entry
            oa @ on @ reselect
            na @ nn @ reselect
            e @ 88 + @ 0 >= if
                # (its label, renamed at the end, under the new name too)
                e @ 112 + dup @ 64 bor !
                e @ na @ nn @ add-alias
            end
        end
        1 cpush-int
    end
end

# --: the aliases' labels (NAME equ the entry's label)
word put-aliases
    nalias @ for
        aliases nalias @ r@ - 16 * +
        with al in
            al @ @ str-text put-name " equ " type
            obuf @ al @ 8 + @ 88 + @ +
            with p in
                while p @ c@ ':' != do
                    p @ c@ emit p p @ 1 + !
                end
            end
            nl
        end
    end
end

# ---- ct-definition-predeclare-all -------------------------------------------

# --: each word the input defines from here on, not defined yet, defined
# now for compile-time code (its body compiled when it runs); its own
# definition, when the parser reaches it, takes its place
word b-predeclare
    flush-direct
    tok-count @ lex-state 0 0 0 0 0
    with tc c e l d mf t n tl dp el eld da dn in
        begin
            token
            tok-len @ 0 == if
                break
            end
            "word" tok= if
                # (one inside a definition: that definition's `end` is
                # missing, as l2c's parse of it finds)
                dp @ 0 > if
                    c @ e @ l @ d @ mf @ t @ n @ tl @
                    tok @ col-of tok-len @ tok-line @
                    with c2 e2 l2 d2 mf2 t2 n2 tl2 cc cl cln in
                        ct-tb-n @
                        with s in
                            "[parser-nested-definition] 'word' inside the definition of '" tb-append
                            da @ dn @ tb-append "': nested definitions are not supported; is an 'end' missing before it, to close '" tb-append
                            da @ dn @ tb-append "'?" tb-append
                            s @ tb-take
                        end
                        ct-tb-n @
                        with m s in
                            "while parsing definition '" tb-append da @ dn @ tb-append "'" tb-append
                            s @ tb-take str-text note+
                            c2 @ e2 @ l2 @ d2 @ mf2 @ t2 @ n2 @ tl2 @ lex-leave
                            tok-count tc @ !
                            dg-col cc @ ! dg-len cl @ ! dg-line cln @ !
                            m @ str-text fail
                        end
                    end
                end
                token
                tok-len @ 0 == if
                    break
                end
                da tok @ ! dn tok-len @ ! dp 1 ! eld 0 !
                tok @ tok-len @ find-name 0 == control-word? not and if
                    add-word dup ct-record dup quiet-def publish
                end
                continue
            end
            dp @ 0 > if
                # (blocks: an `if` on the line of an `else` of the block
                # open continues its chain)
                "if" tok= if
                    tok-line @ el @ == dp @ eld @ == and not if dp dp @ 1 + ! end
                else
                    "while" tok= "for" tok= or "begin" tok= or "with" tok= or "match" tok= or if
                        dp dp @ 1 + !
                    end
                end
                "else" tok= if el tok-line @ ! eld dp @ ! end
                "end" tok= "again" tok= or "until" tok= or if
                    dp @ eld @ == if eld 0 ! end
                    dp dp @ 1 - !
                end
            end
        again
        c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
        tok-count tc @ !
    end
end

# ---- C functions at compile time --------------------------------------------
#
# l2s has no C library: a helper process linked with it (built by nasm and
# ld the first time) maps l2s's memory (a memfd, at the same addresses),
# finds a function with dlsym and runs the code l2s makes to call it, as a
# compiled program calls it.

# the helper, in assembly: memory mapped from fd 3, requests read from fd
# 4 (op, then three numbers; op 1: dlsym of the name at the first, op 2:
# the code at the first run with r12 and r13 the next two), replies (a
# number) written to fd 5
word helper-text
    "bits 64\ndefault rel\nglobal _start\nextern dlsym\nsection .bss\nbuf: resq 4\nsection .text\n_start:\n    and rsp, -16\n    mov rdi, 0x20000000\n    mov rsi, 0x40000000\n    mov rdx, 3\n    mov r10, 0x11\n    mov r8, 3\n    xor r9, r9\n    mov eax, 9\n    syscall\n    mov rdi, 0x60000000\n    mov rsi, 0x1000000\n    mov rdx, 7\n    mov r10, 0x11\n    mov r8, 3\n    mov r9, 0x40000000\n    mov eax, 9\n    syscall\n    mov rdi, 0x61000000\n    mov rsi, 0x10000000\n    mov rdx, 3\n    mov r10, 0x11\n    mov r8, 3\n    mov r9, 0x41000000\n    mov eax, 9\n    syscall\n    mov qword [buf], 1\n.reply:\n    mov edi, 5\n    lea rsi, [buf]\n    mov edx, 8\n    mov eax, 1\n    syscall\n    mov edi, 4\n    lea rsi, [buf]\n    mov edx, 32\n    xor eax, eax\n    syscall\n    cmp rax, 32\n    jne .exit\n    cmp qword [buf], 1\n    je .sym\n    mov rcx, [buf + 8]\n    mov r12, [buf + 16]\n    mov r13, [buf + 24]\n    call rcx\n    mov [buf], r12\n    jmp .reply\n.sym:\n    xor edi, edi\n    mov rsi, [buf + 8]\n    call dlsym wrt ..plt\n    mov [buf], rax\n    jmp .reply\n.exit:\n    mov eax, 60\n    xor edi, edi\n    syscall\n"
end

# fd addr n -- flag: n bytes read (all of them)
word read-full
    with fd a n in
        while n @ 0 > do
            fd @ a @ n @ sys-read
            dup 0 <= if
                drop 0 ret
            end
            with got in
                a a @ got @ + ! n n @ got @ - !
            end
        end
        1
    end
end

# op x y z -- reply: a request to the helper and its reply
word helper-ask
    helper-io
    with op x y z b in
        b @ op @ ! b @ 8 + x @ ! b @ 16 + y @ ! b @ 24 + z @ !
        helper-out @ b @ 32 write-all
        helper-in @ b @ 8 read-full not if
            "the helper calling C functions at compile time stopped (a fault in C code?)" fail-tok
        end
        b @ @
    end
end

# --: the helper running (built and started the first time)
word helper-init
    helper-in @ if
        ret
    end
    mem-fd @ 0 < if
        "cannot call C functions at compile time: l2s's memory cannot be shared" fail-tok
    end
    asm-init
    # (its source, as the .s file; built beside it)
    helper-text asm-nasm-src not if
        "cannot call C functions at compile time: cannot write the helper" fail-tok
    end
    ct-tb-n @
    with s in
        "nasm -f elf64 -o '" tb-append 1 asm-tmp tb-append ".o' '" tb-append 0 asm-tmp tb-append
        "' && ld -o '" tb-append 1 asm-tmp tb-append "' '" tb-append 1 asm-tmp tb-append
        ".o' -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm >/dev/null 2>&1; s=$?; rm -f '" tb-append
        1 asm-tmp tb-append ".o' '" tb-append 0 asm-tmp tb-append "'; exit $s" tb-append
        ct-tb s @ + ct-tb-n @ s @ - sh-run
        ct-tb-n s @ !
        0 != if
            "cannot call C functions at compile time: the helper cannot be built (nasm, ld, libc)" fail-tok
        end
    end
    # (two pipes: requests, replies)
    # (close-on-exec: the helper has only its own ends, as 3, 4 and 5,
    # and sees the end of its requests when l2s ends)
    helper-io
    with b in
        b @ 0x80000 2 293 syscall drop
        b @ 8 + 0x80000 2 293 syscall drop
        b @ @ 0xffffffff band b @ @ 32 shr b @ 8 + @ 0xffffffff band b @ 8 + @ 32 shr
        with qr qw pr pw in
            1 asm-tmp drop asm-cmd
            with path args in
                args @ path @ ! args @ 8 + 0 !
                0 57 syscall
                dup 0 == if
                    drop
                    mem-fd @ 100 2 33 syscall drop
                    qr @ 101 2 33 syscall drop
                    pw @ 102 2 33 syscall drop
                    100 3 2 33 syscall drop
                    101 4 2 33 syscall drop
                    102 5 2 33 syscall drop
                    path @ args @ argv argc 1 + 8 * + 3 59 syscall drop
                    127 1 60 syscall
                end
                0 < if
                    "cannot call C functions at compile time: cannot start the helper" fail-tok
                end
            end
            qr @ sys-close drop pw @ sys-close drop
            helper-out qw @ ! helper-in pr @ !
            # (ready: its memory mapped; its file no longer needed)
            pr @ b @ 8 read-full not if
                "cannot call C functions at compile time: the helper did not start" fail-tok
            end
            1 asm-tmp drop 1 87 syscall drop
        end
    end
end

# addr n -- flag: the text written to the .s file
word asm-nasm-src
    with a n in
        0 asm-tmp drop 0x241 0x180 sys-open
        dup 0 < if
            drop 0 ret
        end
        with fd in
            fd @ a @ n @ write-all
            fd @ sys-close drop
        end
        1
    end
end

# entry extra -- code: the code calling the extern (its arguments on the
# data stack, as a compiled program calls it; extra: a variadic one's
# count of extra arguments)
word extern-code
    with e x in
        # (its text as a call in a word, made in a buffer of its own)
        obuf @ on @ pushed @ lit-at @ lit-end @ lit-val @
        with ob o pu la le lv in
            obuf cap-buf ! on 0 ! pushed -1 !
            lit-at 0 ! lit-end 0 ! lit-val x @ !
            e @ put-extern-call
            cap-buf on @ ct-str
            obuf ob @ ! on o @ ! pushed pu @ ! lit-at la @ ! lit-end le @ ! lit-val lv @ !
        end
        # (the function's address, found by the helper, in a cell)
        data-next @ dup 16 + data-next swap !
        with txt slot in
            ct-tb-n @
            with s in
                e @ put-symbol-tb
                0 tb-byte
                1 s @ ct-tb + 0 0 helper-ask
                ct-tb-n s @ !
            end
            dup 0 == if
                ct-tb-n @
                with s in
                    "extern '" tb-append e @ @ e @ 8 + @ tb-append "' is not a function in this process" tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            slot @ swap !
            ct-tb-n @
            with s in
                "bits 64\norg " tb-append code-next @ tb-dec '\n' tb-byte
                0 put-equs
                "__l2s_word:\n" tb-append
                txt @ str-text
                with p e2 in
                    e2 p @ e2 @ + !
                    while p @ e2 @ < do
                        p @
                        with q in
                            while q @ e2 @ < if q @ c@ '\n' != else 0 end do
                                q q @ 1 + !
                            end
                            q @ p @ - 10 >= if p @ 10 "    call $" s= else 0 end if
                                "    call qword [" tb-append slot @ tb-dec "]\n" tb-append
                            else
                                p @ q @ p @ - tb-append '\n' tb-byte
                            end
                            p q @ 1 + !
                        end
                    end
                end
                "    ret\n" tb-append
                ct-tb s @ + ct-tb-n @ s @ - asm-nasm
                ct-tb-n s @ !
                not if
                    "an extern's call at compile time cannot be assembled" fail-tok
                end
            end
        end
        code-next @ asm-code-base asm-code-size + code-next @ - asm-read
        dup 0 < if
            "out of memory for code at compile time" fail-tok
        end
        code-next @
        with len c in
            code-next c @ len @ + 15 + -16 band !
            c @
        end
    end
end

# entry extra -- code: extern-code, made once for each
word extern-code-once
    over over 32 shl +
    with e x key in
        njit @ for
            asm-jit njit @ r@ - 16 * +
            dup @ key @ == if
                8 + @ ret
            end
            drop
        end
        e @ x @ extern-code
        asm-jit njit @ 16 * + dup key @ ! 8 + over !
        njit njit @ 1 + !
    end
end

# entry --: the extern's C name, in the text buffer
word put-symbol-tb
    dup @ swap 8 + @
    with a n in
        n @
        while dup 0 > if dup 1 - a @ + c@ '.' != else 0 end do
            1 -
        end
        a @ over + n @ rot - tb-append
    end
end

# entry --: the extern called at compile time, as l2c calls it: a string
# (or a token) as the address of its text, nil as 0
word extern-run
    dup 40 + @
    with e sig in
        helper-init asm-place
        0
        sig @ 16 + @ if
            drop cpop-int
            dup 0 < if
                "a variadic extern's argument count must not be negative" fail-tok
            end
        end
        with x in
            sig @ 24 + @ if 0 else sig @ 8 + @ end x @ +
            e @ x @ extern-code-once
            "dstack_top" sym-find "rstack_top" sym-find
            with argc fn top rtop in
                ct-sp @ ct-floor @ - 16 / argc @ < if
                    "compile-time stack underflow" fail-tok
                end
                top @ argc @ 8 * -
                with sp in
                    argc @ for
                        sp @ argc @ r@ - 8 * +
                        cpop
                        with k v in
                            k @ 0 == if
                                v @ !
                            else
                                k @ 1 == if
                                    v @ 8 + !
                                else
                                    k @ 3 == if
                                        v @ @ 8 + !
                                    else
                                        k @ 7 == if
                                            0 !
                                        else
                                            drop "an extern takes an integer or a string at compile time" fail-tok
                                        end
                                    end
                                end
                            end
                        end
                    end
                    2 fn @ sp @ rtop @ helper-ask
                    dup top @ > if
                        "an extern at compile time left its data stack" fail-tok
                    end
                    with nsp in
                        top @ nsp @ - 8 /
                        with nres in
                            nres @ for
                                top @ nres @ r@ - 1 + 8 * - @ cpush-int
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---- Compile-error recovery -------------------------------------------------
#
# As in l2c, an error a handler may repair (an unknown word in compile-time
# code, or one a definition calls) is published as compiler.error (and
# compiler.error.CATEGORY) while someone listens: the handler can register
# definitions (ct-definition-register-source) and resume, and the word is
# looked up again, until the retry limit of the chain of attempts.  A
# definition registered gets a compile-time meaning at once and its code
# after the input, as text ct-parser-inject puts there.

# A restore point (48 bytes): its id, stage (1 parse, 2 emit), position,
# lexeme, line and column.

# stage -- addr n
word rec-stage-name
    1 == if
        "parse"
    else
        "emit"
    end
end

# stage -- id: a restore point at the token
word point-add
    rec-next @ 1 + tok-count @ 1 +
    over over < if
        swap
    end
    drop
    rpoints npoints @ 63 band 48 * +
    with st id p in
        rec-next id @ !
        p @ id @ !
        p @ 8 + st @ !
        p @ 16 + tok-count @ !
        p @ 24 + tok @ tok-len @ ct-str !
        p @ 32 + tok-line @ !
        tok @
        with q in
            file @ 0 != if
                while q @ file @ 40 + @ > if q @ 1 - c@ '\n' != else 0 end do
                    q q @ 1 - !
                end
            end
            p @ 40 + tok @ q @ - 1 + !
        end
        npoints npoints @ 1 + !
        id @
    end
end

# id -- point (0: none)
word point-find
    with id in
        npoints @ 64 > if 64 else npoints @ end
        for
            rpoints npoints @ r@ - 63 band 48 * +
            dup @ id @ == if
                ret
            end
            drop
        end
        0
    end
end

# point -- map
word point-value
    map-make
    with p m in
        m @ "id" 0 p @ @ map-sput
        m @ "stage" 1 p @ 8 + @ rec-stage-name ct-str map-sput
        m @ "pos" 0 p @ 16 + @ map-sput
        m @ "lexeme" 1 p @ 24 + @ map-sput
        m @ "line" 0 p @ 32 + @ map-sput
        m @ "column" 0 p @ 40 + @ map-sput
        m @
    end
end

# -- map: the chain's attempt and limit
word rec-progress
    map-make
    dup "attempt" 0 rec-attempt @ map-sput
    dup "limit" 0 rec-chain-limit @ map-sput
end

# msg stage ca cn ka kn -- map: a diagnostic (msg: a string)
word diag-make
    map-make
    with m st ca cn ka kn d in
        d @ "diagnostic" 0 1 map-sput
        d @ "severity" 1 "error" ct-str map-sput
        d @ "code" 1 ca @ cn @ ct-str map-sput
        d @ "category" 1 ka @ kn @ ct-str map-sput
        d @ "phase" 1 dg-cats ca @ cn @ tab-find if 2 tab-field else 2drop "unclassified" end ct-str map-sput
        d @ "message" 1 m @ map-sput
        d @ "primary" 7 0 map-sput
        d @ "related" 2 list-make map-sput
        d @
    end
end

# msg ca cn --: the error being dispatched, as it is printed if a handler
# fails (pend-buf)
inline word pend-da 0x200009f0 end      # the name an unknown word's report suggests
inline word pend-dn 0x200009f8 end      # one for (text, length; 0: none)

word pend-make
    dg-n @ dg-errs @ rec-term @ dg-col @ dg-len @ dg-line @ dg-emit @
    with m ca cn sn se st c1 c2 c3 em in
        ct-tb-n @
        with s in
            "[" tb-append ca @ cn @ tb-append "] " tb-append m @ str-text tb-append
            pend-dn @ if
                pend-da @ pend-dn @ did-you-mean
                pend-dn 0 !
            end
            s @ tb-take str-text 0 0
            rec-f @ if rec-f @ rec-ln @ else file @ tok-line @ end dg-error 2drop
        end
        dg-buf sn @ + pend-buf dg-n @ sn @ - copy-bytes
        pend-n dg-n @ sn @ - !
        dg-n sn @ ! dg-errs se @ ! rec-term st @ !
        dg-col c1 @ ! dg-len c2 @ ! dg-line c3 @ ! dg-emit em @ !
    end
end

# payload category --: compiler.error.CATEGORY and compiler.error
word rec-publish
    ct-cfloor @ ct-op-loc @
    with pl ka fl ol in
        # (handlers run as l2c runs them, once the error has unwound: their
        # compile-time stack is their own)
        ct-cfloor cs-n @ ! ct-op-loc 0 !
        # (and their errors at their own places)
        dg-col @ dg-len @ dg-line @ dg-emit @
        with c1 c2 c3 em in
            dg-col 0 ! dg-emit 0 !
            pl @ ka @ rec-publish-all
            dg-col c1 @ ! dg-len c2 @ ! dg-line c3 @ ! dg-emit em @ !
        end
        ct-cfloor fl @ ! ct-op-loc ol @ !
        pend-n 0 !
    end
end

word rec-publish-all
    with pl ka in
        ct-tb-n @
        with s in
            "compiler.error." tb-append ka @ str-text tb-append
            s @ tb-take str-text pl @ ev-publish
        end
        "compiler.error" pl @ ev-publish
    end
end

# msg stage ca cn ka kn --: an error no handler may resume, dispatched to
# them (one failing reports it, then its own error)
word rec-terminal
    with m st ca cn ka kn in
        nsubs @ 0 == events-off @ or if
            ret
        end
        m @ st @ ca @ cn @ ka @ kn @ diag-make
        ka @ kn @ ct-str
        with d kat in
            m @ ca @ cn @ pend-make pend-term 1 !
            map-make
            with pl in
                pl @ "diagnostic" 8 d @ map-sput
                pl @ "recoverable" 0 0 map-sput
                pl @ "terminal" 0 1 map-sput
                rec-done 1 !
                pl @ kat @ rec-publish
                rec-done 0 !
            end
        end
    end
end

# msg stage ca cn ka kn -- flag: the error dispatched to handlers, and one
# of them resumed (the caller tries again)
word recover
    rec-done 1 !
    recover-dispatch
    dup if
        rec-done 0 !
    end
end

word recover-dispatch
    with m st ca cn ka kn in
        nsubs @ 0 == events-off @ or if
            0 ret
        end
        m @ st @ ca @ cn @ ka @ kn @ diag-make
        ka @ kn @ ct-str
        with d kat in
            rec-chain @ st @ == rec-active @ 0 == and if
                rec-attempt @ rec-chain-limit @ >= if
                    # (the retry limit reached: published as terminal)
                    rec-term rec-chain-limit @ !
                    rec-chain 0 !
                    m @ ca @ cn @ pend-make pend-term 1 !
                    map-make
                    with pl in
                        pl @ "diagnostic" 8 d @ map-sput
                        pl @ "recoverable" 0 0 map-sput
                        pl @ "terminal" 0 1 map-sput
                        pl @ kat @ rec-publish
                    end
                    0 ret
                end
            else
                rec-chain st @ ! rec-attempt 0 ! rec-chain-limit rec-limit @ !
            end
            rec-attempt rec-attempt @ 1 + !
            st @ point-add
            rec-active @ rec-resume @ rec-point @ map-make
            with id sva svr svp pl in
                pl @ "diagnostic" 8 d @ map-sput
                pl @ "recoverable" 0 1 map-sput
                pl @ "recovery" 8 rec-progress map-sput
                pl @ "restore-point-id" 0 id @ map-sput
                pl @ "restore-point" 8 id @ point-find point-value map-sput
                rec-active st @ ! rec-resume 0 ! rec-point id @ !
                m @ ca @ cn @ pend-make pend-term 0 !
                pl @ kat @ rec-publish
                rec-resume @
                rec-active sva @ ! rec-resume svr @ ! rec-point svp @ !
                dup not if
                    rec-chain 0 !
                end
            end
        end
    end
end

# id word-addr word-n --: an integer restore-point id popped
word cpop-point-id
    with wa wn in
        cpop
        with k v in
            k @ 0 != if
                ct-tb-n @
                with s in
                    wa @ wn @ tb-append " expects an integer restore-point id, got " tb-append
                    k @ match
                        [0] => "int" [1] => "str" [2] => "list" [7] => "nil" [8] => "map"
                        [_] => "a value of another kind"
                    end
                    tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            v @
        end
    end
end

word b-rec-list
    list-make
    with l in
        npoints @ 64 > if 64 else npoints @ end
        for
            l @ 8 rpoints npoints @ r@ - 63 band 48 * + point-value list-push
        end
        2 l @ cpush
    end
end

word b-rec-get
    "ct-recovery-get-restore-point" cpop-point-id
    dup point-find
    with id p in
        p @ 0 == if
            ct-tb-n @
            with s in
                "[recovery-restore-point-invalid] unknown restore point " tb-append id @ tb-dec
                s @ tb-take str-text fail-tok
            end
        end
        8 p @ point-value cpush
    end
end

word b-rec-jump
    "ct-recovery-jump" cpop-point-id
    dup point-find
    with id p in
        rec-active @ 0 == if
            "[recovery-operation-unavailable] ct-recovery-jump is only available while a recoverable error is being dispatched" fail-tok
        end
        p @ 0 == if 1 else p @ 8 + @ rec-active @ != end if
            ct-tb-n @
            with s in
                "[recovery-restore-point-invalid] restore point " tb-append id @ tb-dec
                " is not valid for this error" tb-append
                s @ tb-take str-text fail-tok
            end
        end
        rec-point id @ !
    end
end

word b-rec-resume
    rec-active @ 0 == if
        "[recovery-operation-unavailable] ct-recovery-resume is only available while a recoverable error is being dispatched" fail-tok
    end
    rec-resume 1 !
    1 cpush-int
end

word b-rec-get-limit rec-limit @ cpush-int end

word b-rec-set-limit
    cpop
    with k v in
        k @ 0 != if 1 else v @ 1 < end if
            "ct-recovery-set-retry-limit expects a positive integer" fail-tok
        end
        rec-limit @ cpush-int
        rec-limit v @ !
    end
end

# addr n --: diagnostic-FIELD: the field of a diagnostic (nil: none)
word b-diag-field
    with a n in
        cpop
        with k m in
            k @ 8 != if
                "a diagnostic-* word expects a diagnostic map" fail-tok
            end
            m @ a @ n @ map-lookup drop cpush
        end
    end
end

# addr n --: the errors of a source given to ct-definition-register-source
# its parse finds at once in l2c (blocks closed wrong, a definition in a
# definition), at their place in it
word rs-check
    tok-count @ lex-state
    with ta tn tc c e l d mf t n tl in
        cur ta @ ! src-end ta @ tn @ + ! lineno 1 ! mfloor mdepth @ !
        # (the blocks open: 1 a definition, 2 while before do, 3 begin, 4
        # another block)
        ct-tb-n @ 0 0 0 0 0
        with sb k da dn wl wc in
            begin
                token
                tok-len @ 0 == if
                    break
                end
                0 0
                with ma mn in
                    k @ 0 == if
                        "word" tok= if
                            token 1 tb-byte k 1 ! da tok @ ! dn tok-len @ !
                        end
                    else
                        "while" tok= if 2 tb-byte k k @ 1 + ! wl tok-line @ ! wc tok @ col-of ! end
                        "begin" tok= if 3 tb-byte k k @ 1 + ! end
                        "if" tok= "for" tok= or "with" tok= or "match" tok= or if
                            4 tb-byte k k @ 1 + !
                        end
                        "do" tok= if
                            ct-tb ct-tb-n @ + 1 - c@ 2 == if ct-tb ct-tb-n @ + 1 - 4 c! end
                        end
                        "again" tok= "until" tok= or if
                            0 sb @
                            with f i in
                                while i @ ct-tb-n @ < do
                                    ct-tb i @ + c@ 3 == if f 1 ! end
                                    i i @ 1 + !
                                end
                                f @ if
                                    ct-tb ct-tb-n @ + 1 - c@ 3 == if
                                        ct-tb-n ct-tb-n @ 1 - ! k k @ 1 - !
                                    end
                                else
                                    "again" tok= if
                                        "[parser-control-underflow] 'again' without a matching 'begin'"
                                    else
                                        "[parser-control-underflow] 'until' without a matching 'begin'"
                                    end
                                    mn swap ! ma swap !
                                end
                            end
                        end
                        "macro" tok= if
                            "[macro-signature-invalid] macro definitions must be top-level forms"
                            mn swap ! ma swap !
                        end
                        ":asm" tok= if
                            "[parser-asm-invalid] asm definitions must be top-level forms"
                            mn swap ! ma swap !
                        end
                        "end" tok= if
                            ct-tb ct-tb-n @ + 1 - c@ 2 == if
                                "[parser-control-mismatch] 'while' loop has no 'do': write 'while <condition> do <body> end'"
                                mn swap ! ma swap !
                            else
                                ct-tb-n ct-tb-n @ 1 - ! k k @ 1 - !
                            end
                        end
                    end
                    mn @ if
                        ct-tb-n sb @ !
                        c @ e @ l @ d @ mf @ t @ n @ tl @
                        tok @ col-of tok-len @ tok-line @
                        with c2 e2 l2 d2 mf2 t2 n2 tl2 cc cl cln in
                            # (the notes of l2c's parse of it: the definition, the
                            # block open)
                            ct-tb-n @
                            with s in
                                "while parsing definition '" tb-append da @ dn @ tb-append "'" tb-append
                                s @ tb-take str-text note+
                                ma @ mn @ "'while' loop" has-text? if
                                    ct-tb-n @
                                    with s2 in
                                        "inside 'while_open' block opened at " tb-append wl @ tb-dec ":" tb-append wc @ tb-dec
                                        s2 @ tb-take str-text note+
                                    end
                                end
                            end
                            c2 @ e2 @ l2 @ d2 @ mf2 @ t2 @ n2 @ tl2 @ lex-leave
                            tok-count tc @ !
                            "<ct-definition-register-source>" dg-pn swap ! dg-pa swap !
                            dg-col cc @ ! dg-len cl @ ! dg-line cln @ !
                            dg-noctx 1 ! dg-nostack 1 !
                            ma @ mn @ fail
                        end
                    end
                end
            again
            ct-tb-n sb @ !
        end
        c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
        tok-count tc @ !
    end
end

# ct-definition-register-source: the text's words defined (seen at once by
# compile-time code), their code compiled after the input; their handles
word b-register-source
    flush-direct
    cpop-text ct-str str-text
    over over rs-check
    tok-count @ lex-state list-make
    with ta tn tc c e l d mf t n tl hs in
        cur ta @ ! src-end ta @ tn @ + ! lineno 1 ! mfloor mdepth @ !
        begin
            token
            tok-len @ 0 == if
                break
            end
            "word" tok= if
                token
                tok-len @ 0 == if
                    break
                end
                control-word? not if
                    add-word dup ct-record dup quiet-def dup publish
                    hs @ 11 rot list-push
                end
            end
        again
        c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
        tok-count tc @ !
        ta @ tail tail-n @ + tn @ copy-bytes
        tail tail-n @ + tn @ + '\n' c!
        tail-n tail-n @ tn @ + 1 + !
        2 hs @ cpush
    end
end

# name --: an unknown word in compile-time code, dispatched (see recover)
# and looked up again when a handler resumes
word ct-unknown
    with nm in
        ct-tb-n @
        with s in
            "unknown word '" tb-append nm @ str-text tb-append "' during compile-time execution" tb-append
            s @ tb-take
        end
        1 "ct-word-unavailable" "ct_execution_error" recover if
            nm @ str-text find-name 0 != if
                rec-chain 0 !
            end
            nm @ ct-late ret
        end
        ct-tb-n @
        with s in
            "[ct-word-unavailable] unknown word '" tb-append nm @ str-text tb-append "' during compile-time execution" tb-append
            s @ tb-take str-text fail
        end
    end
end

# ref --: a word a definition calls that is not defined, dispatched (see
# recover) and looked up again (the definitions registered compiled) when a
# handler resumes
word ref-unknown
    with e in
        begin
            # (at the call: the place of the handlers' errors)
            file e @ 16 + @ ! tok-line e @ 24 + @ !
            tok e @ @ ! tok-len e @ 8 + @ !
            ct-tb-n @
            with s in
                "unknown word '" tb-append e @ @ e @ 8 + @ tb-append "'" tb-append
                s @ tb-take
            end
            # (its report, made for the handlers too, at the call)
            dg-emit e @ 40 + @ !
            dg-col e @ 32 + @ ! dg-len 1 ! dg-line e @ 24 + @ !
            pend-da e @ @ ! pend-dn e @ 8 + @ !
            2 "emission-unknown-word" "emission_error" recover pend-dn 0 ! not if
                dg-emit e @ 40 + @ !
                dg-col e @ 32 + @ ! dg-len 1 ! dg-line e @ 24 + @ !
                ct-tb-n @
                with s in
                    "[emission-unknown-word] unknown word '" tb-append e @ @ e @ 8 + @ tb-append "'" tb-append
                    e @ @ e @ 8 + @ did-you-mean
                    s @ tb-take str-text 0 0 e @ 16 + @ e @ 24 + @ fail-at
                end
            end
            compile-tail
            e @ @ e @ 8 + @ find-name 0 != if
                rec-chain 0 ! file 0 ! ret
            end
        again
    end
end

# ---- Diagnostics raised by compile-time code --------------------------------

# k --: the name of a value's kind, as l2c's messages give it
word kind-text
    match
        [0] => "integer" [1] => "string" [2] => "list" [3] => "token" [4] => "syntax"
        [7] => "nil" [8] => "map"
        [_] => "handle"
    end
end

# word-addr word-n -- msg: a string popped (else an error naming the word)
word cpop-string-for
    with wa wn in
        cpop
        with k v in
            k @ 1 != if
                ct-tb-n @
                with s in
                    wa @ wn @ tb-append " expects a string, got " tb-append k @ kind-text tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            v @
        end
    end
end

# sev-addr sev-n code-addr code-n msg --: printed on stderr as
# "SEV[CODE]: MSG" and recorded (ct-diagnostic-list)
word diag-record
    with sa sn ca cn m in
        # (as l2c reports it: at the compile-time op running, in the
        # diagnostics told at the end; a warning counted)
        ct-op-loc @ if
            ct-op-loc @ 40 * ct-locs +
            with l in
                l @ @ file-abs-path str-text
                with pa pn in
                    sa @ sn @ ca @ cn @ m @ str-text pa @ pn @ l @ 8 + @ l @ 16 + @ 1 dg-render
                end
            end
        else
            sa @ sn @ ca @ cn @ m @ str-text 0 0 0 0 0 dg-render
        end
        sa @ sn @ "warning" s= if dg-warns dg-warns @ 1 + ! end
        diag-list @ 0 == if
            diag-list list-make !
        end
        map-make
        with d in
            d @ "severity" 1 sa @ sn @ ct-str map-sput
            d @ "code" 1 ca @ cn @ ct-str map-sput
            d @ "category" 7 0 map-sput
            d @ "phase" 1 "ct-diagnostic" ct-str map-sput
            d @ "message" 1 m @ map-sput
            d @ "primary" 7 0 map-sput
            d @ "related" 2 list-make map-sput
            diag-list @ 8 d @ list-push
        end
    end
end

word b-diag-list
    diag-list @ 0 == if
        diag-list list-make !
    end
    2 diag-list @ deep-copy cpush
end

word b-diag-warning
    "ct-diagnostic-warning" cpop-string-for
    with m in
        "warning" "ct-warning-raised" m @ diag-record
    end
end

word b-diag-note
    "ct-diagnostic-note" cpop-string-for
    with m in
        "note" "ct-note-raised" m @ diag-record
    end
end

# file line column -- n: the length of the word at that place of the file
# (up to white space; at least 1)
word word-len-at
    with f ln c in
        f @ @ f @ 8 + @ ln @ source-line if
            c @ 1 - 0
            with a n i k in
                while i @ n @ < if a @ i @ + c@ c-space? not else 0 end do
                    i i @ 1 + ! k k @ 1 + !
                end
                k @ 1 max
            end
        else
            2drop 1
        end
    end
end

# --: the next error's last note: where the compile-time code raising it is
word raised-note
    ct-op-loc @ if
        ct-op-loc @ 40 * ct-locs +
        ct-tb-n @
        with l s in
            "raised by compile-time code at: " tb-append l @ @ file-abs-path str-text tb-append ":" tb-append
            l @ 8 + @ tb-dec ":" tb-append l @ 16 + @ tb-dec
            s @ tb-take str-text dg-xn swap ! dg-xa swap !
        end
    end
end

# word-addr word-n --: MSG LINE COLUMN popped: an error "MSG (at LINE:COLUMN)"
word b-error-at
    with wa wn in
        cpop cpop
        with ck cv lk lv in
            wa @ wn @ cpop-string-for
            with m in
                lk @ 0 != ck @ 0 != or if
                    ct-tb-n @
                    with s in
                        wa @ wn @ tb-append ": line and column must be integers" tb-append
                        s @ tb-take str-text fail-tok
                    end
                end
                lv @ 1 < cv @ 1 < or if
                    ct-tb-n @
                    with s in
                        wa @ wn @ tb-append ": line and column are 1-based" tb-append
                        s @ tb-take str-text fail-tok
                    end
                end
                # (at that line and column of the file parsed, the last
                # token's length marked)
                wa @ wn @ "ct-parser-error-at" s= if
                    raised-note
                    dg-col cv @ ! dg-len file @ lv @ cv @ word-len-at ! dg-line lv @ !
                    ct-tb-n @
                    with s in
                        "[ct-parser-error-raised] " tb-append m @ str-text tb-append
                        s @ tb-take str-text 0 0 file @ lv @ fail-at
                    end
                end
                ct-tb-n @
                with s in
                    m @ str-text tb-append " (at " tb-append lv @ tb-dec ":" tb-append cv @ tb-dec ")" tb-append
                    s @ tb-take str-text fail
                end
            end
        end
    end
end

# map key-addr key-n -- flag: the map has the string key
word map-has-key?
    map-lookup nip nip
end

# word-addr word-n -- map: a Diagnostic popped
word cpop-diag
    with wa wn in
        cpop
        with k m in
            k @ 8 == if
                m @ "diagnostic" map-has-key?
            else
                0
            end
            not if
                ct-tb-n @
                with s in
                    wa @ wn @ tb-append " expects a Diagnostic, got " tb-append k @ kind-text tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            m @
        end
    end
end

# map addr n -- payload: a string field's text record (0: not a string)
word map-str-field
    map-lookup drop
    swap 1 == if
        ret
    end
    drop 0
end

word b-diag-raise
    "ct-diagnostic-raise" cpop-diag
    with d in
        d @ "severity" map-str-field
        with sv in
            sv @ 0 == if 1 else sv @ str-text "error" s= not end if
                ct-tb-n @
                with s in
                    "ct-diagnostic-raise accepts only error Diagnostics, got a " tb-append
                    sv @ if sv @ str-text tb-append end
                    "; use ct-diagnostic-warning or ct-diagnostic-note" tb-append
                    s @ tb-take str-text fail-tok
                end
            end
        end
        ct-tb-n @
        with s in
            "error[" tb-append d @ "code" map-str-field str-text tb-append "]: " tb-append
            d @ "message" map-str-field str-text tb-append
            s @ tb-take str-text fail
        end
    end
end

# addr n -- flag: a lowercase snake_case category
word category-ok?
    with a n in
        n @ 0 == if
            0 ret
        end
        a @ c@ dup 'a' >= swap 'z' <= and not if
            0 ret
        end
        0 0
        with i us in
            while i @ n @ < do
                a @ i @ + c@
                with c in
                    c @ '_' == if
                        us @ i @ n @ 1 - == or if
                            0 ret
                        end
                        us 1 !
                    else
                        c @ 'a' >= c @ 'z' <= and c @ '0' >= c @ '9' <= and or not if
                            0 ret
                        end
                        us 0 !
                    end
                end
                i i @ 1 + !
            end
        end
        1
    end
end

# kind payload -- flag: a source origin (a map with path and start_line)
word origin?
    with k m in
        k @ 8 == if
            m @ "path" map-has-key? m @ "start_line" map-has-key? and
        else
            0
        end
    end
end

# addr n --: diagnostic-new's error
word dn-fail
    with a n in
        ct-tb-n @
        with s in
            "diagnostic-new: " tb-append a @ n @ tb-append
            s @ tb-take str-text fail-tok
        end
    end
end

word b-diag-new
    cpop cpop cpop cpop cpop cpop cpop
    with rk rv pk pv mk mv hk hv kk kv ck cv sk sv in
        sk @ 1 == if
            sv @ str-text "error" s= sv @ str-text "warning" s= or sv @ str-text "note" s= or
        else
            0
        end
        not if
            "severity must be error, warning, or note" dn-fail
        end
        ck @ 1 != if 1 else cv @ @ 0 == end if
            "code must be a non-empty string" dn-fail
        end
        sv @ str-text "error" s= if
            kk @ 1 == if kv @ str-text category-ok? else 0 end not if
                "an error needs a lowercase snake_case category" dn-fail
            end
        else
            kk @ 7 != if
                ct-tb-n @
                with s in
                    "a " tb-append sv @ str-text tb-append " must have category nil" tb-append
                    s @ tb-take str-text dn-fail
                end
            end
        end
        hk @ 7 != if
            hk @ 1 != if 1 else hv @ @ 0 == end if
                "phase must be a non-empty string or nil" dn-fail
            end
        end
        mk @ 1 != if
            "message must be a string" dn-fail
        end
        pk @ pv @ origin? not if
            "primary must be a SourceOrigin" dn-fail
        end
        rk @ 2 != if
            "related must be a list" dn-fail
        end
        list-make
        with recs in
            rv @ @ for
                rv @ rv @ @ r@ - list-at val@
                with ik iv in
                    ik @ 8 != if
                        "a related record must be a map" dn-fail
                    end
                    iv @ @ @ for
                        iv @ @ iv @ @ @ r@ - list-at val@
                        with yk yv in
                            yk @ 1 != if
                                1
                            else
                                yv @ str-text "kind" s= yv @ str-text "message" s= or yv @ str-text "origin" s= or not
                            end
                            if
                                "a related record has an unknown key" dn-fail
                            end
                        end
                    end
                    iv @ "kind" map-lookup
                    with xk xv xf in
                        xf @ if xk @ 1 == if xv @ @ 0 != else 0 end else 0 end not if
                            "a related record needs a non-empty string 'kind'" dn-fail
                        end
                        iv @ "message" map-lookup
                        with gk gv gf in
                            gf @ if gk @ 1 != else 0 end if
                                "a related 'message' must be a string" dn-fail
                            end
                            iv @ "origin" map-lookup
                            with ok ov of in
                                of @ if ok @ ov @ origin? else 0 end not if
                                    "a related record needs a SourceOrigin 'origin'" dn-fail
                                end
                                map-make
                                with rec in
                                    rec @ "kind" xk @ xv @ map-sput
                                    gf @ if
                                        rec @ "message" gk @ gv @ map-sput
                                    end
                                    rec @ "origin" ok @ ov @ map-sput
                                    recs @ 8 rec @ list-push
                                end
                            end
                        end
                    end
                end
            end
            map-make
            with d in
                d @ "diagnostic" 0 1 map-sput
                d @ "severity" sk @ sv @ map-sput
                d @ "code" ck @ cv @ map-sput
                d @ "category" kk @ kv @ map-sput
                d @ "phase" hk @ hv @ map-sput
                d @ "message" mk @ mv @ map-sput
                d @ "primary" pk @ pv @ map-sput
                d @ "related" 2 recs @ map-sput
                8 d @ cpush
            end
        end
    end
end

# ---- Source origins ---------------------------------------------------------
#
# As l2c's: a map of path, start and end (in code points from the text's
# start), start_line, start_column, end_line and end_column.

# file -- str: the file's path, absolute
word file-abs-path
    with f in
        ct-tb-n @
        with s in
            f @ @ c@ '/' != if
                s @ ct-tb + 4096 2 79 syscall 0 > if
                    s @ ct-tb +
                    0
                    with p m in
                        while p @ m @ + c@ 0 != do
                            m m @ 1 + !
                        end
                        ct-tb-n s @ m @ + !
                        '/' tb-byte
                    end
                end
            end
            f @ @ f @ 8 + @ tb-append
            s @ tb-take
        end
    end
end

# text-addr path start end -- map: the origin of bytes start to end of
# the text (a NUL ends it)
word text-origin
    0 0 1 1 1 1 0 1 1 0 0
    with t path sb eb so eo sl sc el ec off ln col i done in
        eb @ sb @ > if eb @ else sb @ end
        with lim in
            while done @ not if i @ lim @ <= else 0 end do
                i @ sb @ == if
                    so off @ ! sl ln @ ! sc col @ !
                end
                i @ eb @ == if
                    eo off @ ! el ln @ ! ec col @ ! done 1 !
                else
                    t @ i @ + c@
                    with c in
                        c @ 0 == if
                            done 1 !
                        else
                            c @ 0xc0 band 0x80 != if
                                off off @ 1 + !
                            end
                            c @ '\n' == if
                                ln ln @ 1 + ! col 1 !
                            else
                                c @ 0xc0 band 0x80 != if
                                    col col @ 1 + !
                                end
                            end
                        end
                    end
                    i i @ 1 + !
                end
            end
        end
        map-make
        with m in
            m @ "path" 1 path @ map-sput
            m @ "start" 0 so @ map-sput
            m @ "end" 0 eo @ map-sput
            m @ "start_line" 0 sl @ map-sput
            m @ "start_column" 0 sc @ map-sput
            m @ "end_line" 0 el @ map-sput
            m @ "end_column" 0 ec @ map-sput
            m @
        end
    end
end

# token -- map: a token value's origin
word token-origin-map
    with tv in
        tv @ 48 + @ if
            tv @ 48 + @ ret
        end
        tv @ 16 + @ tv @ 32 + @
        with f p in
            f @ 0 != p @ 0 != and if
                p @ f @ 40 + @ >= p @ f @ 32 + @ < and
            else
                0
            end
            if
                f @ 40 + @ f @ file-abs-path p @ f @ 40 + @ - dup tv @ 40 + @ + text-origin
            else
                "" drop 0 "<eval>" ct-str 0 0 text-origin
            end
        end
    end
end

word b-token-origin
    3 cpop-kind token-origin-map 8 swap cpush
end

# token-from-origin [* | lexeme origin] -> [* | token]
word b-token-from-origin
    cpop cpop
    with ok ov lk lv in
        ok @ 8 == if
            ov @ "start_line" map-has-key? ov @ "start_column" map-has-key? and
            ov @ "start" map-has-key? and ov @ "end" map-has-key? and
        else
            0
        end
        not if
            ct-tb-n @
            with s in
                "token-from-origin expects a SourceOrigin, got " tb-append ok @ kind-text tb-append
                s @ tb-take str-text fail-tok
            end
        end
        lk @ 3 == if
            lv lv @ @ !
        else
            lk @ 1 != if
                ct-tb-n @
                with s in
                    "token-from-origin expects a lexeme string, got " tb-append lk @ kind-text tb-append
                    s @ tb-take str-text fail-tok
                end
            end
        end
        lv @ @ 0 == if
            "token-from-origin: lexeme must not be empty" fail-tok
        end
        56 ct-alloc
        with tv in
            tv @ lv @ !
            tv @ 8 + ov @ "start_line" map-lookup drop nip !
            tv @ 16 + file @ !
            tv @ 24 + ov @ "start_column" map-lookup drop nip
            dup 1 < if
                drop 1
            end
            !
            tv @ 32 + 0 ! tv @ 40 + 0 !
            tv @ 48 + ov @ !
            3 tv @ cpush
        end
    end
end

# token-slice [* | token start end] -> [* | token]: code points start to end
word b-token-slice
    cpop cpop 3 cpop-kind
    with ek ev sk sv tv in
        ek @ 0 != sk @ 0 != or if
            "token-slice: start and end must be integers" fail-tok
        end
        tv @ @ str-text
        with a n in
            a @ n @ cp-count
            with len in
                sv @ 0 >= sv @ ev @ < and ev @ len @ <= and not if
                    ct-tb-n @
                    with s in
                        "token-slice: [" tb-append sv @ tb-dec ", " tb-append ev @ tb-dec
                        ") is not a non-empty range of '" tb-append a @ n @ tb-append "'" tb-append
                        s @ tb-take str-text fail-tok
                    end
                end
            end
            a @ n @ sv @ cp-offset a @ n @ ev @ cp-offset
            with from to in
                56 ct-alloc
                with pc in
                    tv @ pc @ 56 copy-bytes
                    pc @ a @ from @ + to @ from @ - ct-str !
                    pc @ 24 + tv @ 24 + @ sv @ + !
                    tv @ 32 + @ if
                        pc @ 32 + tv @ 32 + @ from @ + !
                        pc @ 40 + to @ from @ - !
                    end
                    3 pc @ cpush
                end
            end
        end
    end
end

# i: the index of the innermost for loop's iteration (the count it began
# with, less what is left)
word b-loop-index
    ct-rp @ 16 -
    dup ct-rstack < if
        drop 0
    else
        for-count @
    end
    dup 0 == if
        "'i' used outside of a for loop" fail-tok
    end
    1 - ct-rp @ 8 - @ - cpush-int
end

# token-expansion-chain: l2s keeps no expansion frames (an empty list)
word b-token-chain
    3 cpop-kind drop 2 list-make cpush
end

# addr n word-addr word-n --: a field of a source origin
word b-origin-field
    with ka kn wa wn in
        cpop
        with k m in
            k @ 8 == if
                m @ ka @ kn @ map-lookup
            else
                0 0 0
            end
            not if
                drop drop
                ct-tb-n @
                with s in
                    wa @ wn @ tb-append " expects a source origin, got " tb-append k @ kind-text tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            cpush
        end
    end
end

# addr n word-addr word-n --: a field of an expansion frame
word b-frame-field
    with ka kn wa wn in
        cpop
        with k m in
            k @ 8 == if
                m @ "expansion-frame" map-has-key?
            else
                0
            end
            if
                m @ ka @ kn @ map-lookup
            else
                0 0 0
            end
            not if
                drop drop
                ct-tb-n @
                with s in
                    wa @ wn @ tb-append " expects an ExpansionFrame, got " tb-append k @ kind-text tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            cpush
        end
    end
end

# source-cursor-span [* | cursor start end] -> [* | origin]
word b-cursor-span
    cpop-int cpop-int 5 cpop-kind
    with e s c in
        s @ 0 < s @ e @ > or if
            "source-cursor-span: a bad range" fail-tok
        end
        c @ @ str-text
        with a n in
            a @ c @ 24 + @ a @ n @ s @ cp-offset a @ n @ e @ cp-offset text-origin
            8 swap cpush
        end
    end
end

# ---- Definitions by handle --------------------------------------------------
#
# A definition's handle (kind 11) is its entry.  The words of l2c that take
# a handle or a name share their work: the flag given says which is popped.

# flag -- entry: the target popped: a definition handle (the flag set) or
# a name (its definition seen; 0: none)
word cpop-target
    if
        11 cpop-kind
    else
        cpop-text find-name
    end
end

# addr -- file: the file whose text the address is in (0: none)
word addr-file
    with a in
        nfiles @ for
            nfiles @ r@ - files entry
            dup 40 + @ a @ <= over 32 + @ a @ > and if
                ret
            end
            drop
        end
        0
    end
end

# entry -- kind payload: the origin of the definition's name (nil: none)
word def-origin
    @
    dup addr-file
    with p f in
        f @ 0 == if
            7 0 ret
        end
        f @ 40 + @ f @ file-abs-path p @ f @ 40 + @ -
        with base path st in
            base @ st @ + 0
            with q k in
                while q @ base @ st @ + 4096 + < if q @ c@ 32 > else 0 end do
                    q q @ 1 + ! k k @ 1 + !
                end
                base @ path @ st @ st @ k @ + text-origin
            end
        end
        8 swap
    end
end

# entry -- addr n: what l2c calls the definition's kind
word def-kind-text
    with e in
        e @ 32 + @ 5 == e @ 112 + @ 2 band or if
            "macro" ret
        end
        e @ 32 + @ 7 == if
            "external" ret
        end
        e @ 112 + @ 16 band if
            "assembly" ret
        end
        "l2"
    end
end

# entry -- map: the definition's record (as ct-definition-get's)
word def-record
    map-make
    with e m in
        m @ "handle" 11 e @ map-sput
        m @ "name" 1 e @ @ e @ 8 + @ ct-str map-sput
        e @ own-of @ 0 > if
            m @ "owner" 1 e @ own-of @ @ map-sput
        else
            m @ "owner" 7 0 map-sput
        end
        m @ "eligible?" 0 e @ entry-eligible? 0 != map-sput
        m @ "priority" 0 e @ 72 + @ map-sput
        m @ "selected?" 0 e @ 80 + @ 0 != map-sput
        m @ "kind" 1 e @ def-kind-text ct-str map-sput
        m @ "immediate?" 0 e @ 112 + @ 1 band 0 != map-sput
        m @ "compile-only?" 0 e @ 112 + @ 4 band 0 != map-sput
        m @ "runtime-only?" 0 e @ 112 + @ 256 band 0 != map-sput
        m @ "inline?" 0 e @ 32 + @ 2 == e @ 112 + @ 128 band 0 != or map-sput
        m @ "preserve?" 0 e @ 112 + @ 512 band 0 != map-sput
        m @ "prefer-l2?" 0 e @ 112 + @ 8 band 0 != map-sput
        m @ "compile-time-intrinsic?" 0 0 map-sput
        m @ "runtime-intrinsic?" 0 0 map-sput
        m @ "emission-intrinsic?" 0 0 map-sput
        m @ "source-origin" e @ def-origin map-sput
        m @
    end
end

# flag --: ct-definition-get(-by-name)
word b-def-get
    cpop-target
    dup 0 == if
        drop 7 0 cpush 0 cpush-int ret
    end
    def-record 8 swap cpush 1 cpush-int
end

# entry -- str: the definition's text, its first token to its end (0:
# not known)
word def-source
    with e in
        e @ 104 + @ 0 == if
            0 ret
        end
        e @ 104 + @ 64 + @ 0 == if
            0 ret
        end
        e @ @ dup addr-file
        with p f in
            f @ 0 == if
                0 ret
            end
            # (back over the keyword)
            p @ f @ 40 + @ back-token
            dup e @ 104 + @ 64 + @ swap - ct-str
        end
    end
end

# addr floor -- addr': the start of the token before addr (not before floor)
word back-token
    with p fl in
        while p @ fl @ > if p @ 1 - c@ 32 <= else 0 end do
            p p @ 1 - !
        end
        while p @ fl @ > if p @ 1 - c@ 32 > else 0 end do
            p p @ 1 - !
        end
        p @
    end
end

# flag --: ct-definition-source(-by-name)
word b-def-source
    cpop-target
    dup if
        def-source
    end
    dup 0 == if
        drop 7 0 cpush 0 cpush-int ret
    end
    1 swap cpush 1 cpush-int
end

# addr n -- count: the definitions of the name not taken away
word def-count
    over over bucket @ 0
    with a n e c in
        while e @ 0 != do
            e @ @ e @ 8 + @ a @ n @ s= e @ own-of @ -1 != and if
                c c @ 1 + !
            end
            e e @ 64 + @ !
        end
        c @
    end
end

# word-addr word-n entry --: an error when a pack owns the definition
word def-owned-check
    with wa wn e in
        e @ own-of @ 0 > if
            ct-tb-n @
            with s in
                wa @ wn @ tb-append ": definition '" tb-append e @ @ e @ 8 + @ tb-append
                "' is owned by language pack '" tb-append e @ own-of @ @ str-text tb-append
                "'; use that pack's operations" tb-append
                s @ tb-take str-text fail-tok
            end
        end
    end
end

# flag entry -- entry: a setter's target (by name: 0 unless the name has
# one definition)
word setter-target
    with h e in
        h @ not e @ 0 != and if
            e @ @ e @ 8 + @ def-count 1 > if
                0 ret
            end
        end
        e @
    end
end

# word-addr word-n flag --: ct-definition-set-priority(-by-name)
word b-def-set-priority
    with wa wn h in
        cpop
        with k v in
            k @ 0 != if
                ct-tb-n @
                with s in
                    wa @ wn @ tb-append ": priority must be an integer" tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            h @ h @ cpop-target setter-target
            with e in
                e @ 0 == if
                    0 cpush-int ret
                end
                wa @ wn @ e @ def-owned-check
                e @ 72 + v @ !
                e @ @ e @ 8 + @ reselect
                1 cpush-int
            end
        end
    end
end

# addr n -- bit: a definition flag's bit (0: not one)
word def-flag-bit
    with a n in
        a @ n @ "immediate" s= if 1 ret end
        a @ n @ "compile-only" s= if 4 ret end
        a @ n @ "runtime-only" s= if 256 ret end
        a @ n @ "inline" s= if 128 ret end
        a @ n @ "preserve" s= if 512 ret end
        0
    end
end

# word-addr word-n flag --: ct-definition-set-flags(-by-name)
word b-def-set-flags
    with wa wn h in
        cpop
        with k m in
            k @ 8 != if
                ct-tb-n @
                with s in
                    wa @ wn @ tb-append " expects a flag map, got " tb-append k @ kind-text tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            m @ @ @ for
                m @ @ m @ @ @ r@ - list-at val@
                m @ 8 + @ m @ @ @ r@ - list-at val@
                with yk yv xk xv in
                    yk @ 1 == if yv @ str-text def-flag-bit else 0 end 0 == if
                        ct-tb-n @
                        with s in
                            wa @ wn @ tb-append ": unknown definition flag '" tb-append
                            yk @ 1 == if yv @ str-text tb-append end
                            "'" tb-append
                            s @ tb-take str-text fail-tok
                        end
                    end
                    xk @ 0 != if
                        ct-tb-n @
                        with s in
                            wa @ wn @ tb-append ": flag '" tb-append yv @ str-text tb-append
                            "' expects an integer or boolean" tb-append
                            s @ tb-take str-text fail-tok
                        end
                    end
                end
            end
            h @ h @ cpop-target setter-target
            with e in
                e @ 0 == if
                    0 cpush-int ret
                end
                m @ @ @ for
                    m @ @ m @ @ @ r@ - list-at val@ nip str-text def-flag-bit
                    m @ 8 + @ m @ @ @ r@ - list-at val@ nip
                    with bit on in
                        on @ if
                            e @ 112 + dup @ bit @ bor !
                        else
                            e @ 112 + dup @ bit @ -1 bxor band !
                        end
                    end
                end
                1 cpush-int
            end
        end
    end
end

# word-addr word-n flag --: ct-definition-set-asm(-by-name)
word b-def-set-asm
    with wa wn h in
        wa @ wn @ cpop-string-for
        h @ h @ cpop-target setter-target
        with t e in
            e @ 0 == if
                0 cpush-int ret
            end
            e @ 112 + @ 16 band not if
                ct-tb-n @
                with s in
                    wa @ wn @ tb-append ": '" tb-append e @ @ e @ 8 + @ tb-append "' is a " tb-append
                    e @ def-kind-text tb-append " definition, not assembly" tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            e @ 120 + t @ !
            e @ 16 + @ if
                t @ str-text
                with ta tn in
                    e @ 16 + ta @ ! e @ 24 + tn @ !
                end
            end
            # (its code at compile time made again)
            njit @ for
                asm-jit njit @ r@ - 16 * +
                dup @ e @ == if
                    -1 !
                else
                    drop
                end
            end
            1 cpush-int
        end
    end
end

# ct-definition-candidates [* | name] -> [* | records]: by priority, the
# newest first
word b-def-candidates
    cpop-text list-make
    with a n out in
        a @ n @ def-count
        dup 8 * ct-alloc
        with cnt arr in
            0 a @ n @ bucket @
            with i e in
                while e @ 0 != do
                    e @ @ e @ 8 + @ a @ n @ s= e @ own-of @ -1 != and if
                        arr @ i @ 8 * + e @ !
                        i i @ 1 + !
                    end
                    e e @ 64 + @ !
                end
            end
            cnt @ for
                -1 0
                with bi bp in
                    cnt @ for
                        cnt @ r@ -
                        with j in
                            arr @ j @ 8 * + @
                            dup if
                                72 + @
                                bi @ 0 < if 1 else dup bp @ > end if
                                    bp swap ! bi j @ !
                                else
                                    drop
                                end
                            else
                                drop
                            end
                        end
                    end
                    out @ 8 arr @ bi @ 8 * + @ def-record list-push
                    arr @ bi @ 8 * + 0 !
                end
            end
        end
        2 out @ cpush
    end
end

# The stack effects declared (ct-definition-set-effect): entry, inputs,
# outputs (-1: nil), 24 bytes each.

# entry -- rec: its declared effect (0: none)
word effect-of
    with e in
        neffs @ for
            effs neffs @ r@ - 24 * +
            dup @ e @ == if
                ret
            end
            drop
        end
        0
    end
end

# word-addr word-n -- n: an effect's count popped (nil: -1)
word cpop-effect-count
    with wa wn in
        cpop
        with k v in
            k @ 7 == if
                -1 ret
            end
            k @ 0 != if 1 else v @ 0 < end if
                ct-tb-n @
                with s in
                    wa @ wn @ tb-append ": an effect count must be a non-negative integer or nil" tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            v @
        end
    end
end

# entry -- flag: a word or an :asm word
word def-has-code?
    with e in
        e @ 32 + @ dup 0 == swap 2 == or e @ 32 + @ 6 == or e @ 112 + @ 2 band not and
    end
end

word b-def-set-effect
    "ct-definition-set-effect" cpop-effect-count
    "ct-definition-set-effect" cpop-effect-count
    cpop-text find-name
    with o i e in
        e @ 0 == if 1 else e @ def-has-code? not end if
            0 cpush-int ret
        end
        e @ effect-of
        dup 0 == if
            drop effs neffs @ 24 * + neffs neffs @ 1 + !
        end
        with r in
            r @ e @ ! r @ 8 + i @ ! r @ 16 + o @ !
        end
        1 cpush-int
    end
end

word b-def-effect
    cpop-text find-name
    with e in
        e @ 0 == if 1 else e @ def-has-code? not end if
            7 0 cpush 7 0 cpush 0 cpush-int ret
        end
        e @ effect-of
        with r in
            r @ 0 == if
                7 0 cpush 7 0 cpush
            else
                r @ 8 + @ dup 0 < if drop 7 0 cpush else cpush-int end
                r @ 16 + @ dup 0 < if drop 7 0 cpush else cpush-int end
            end
        end
        1 cpush-int
    end
end

# ---- Parser positions, checkpoints and sessions -----------------------------
#
# l2s reads its input as it goes: a position it can go back to is one whose
# reader state was kept (ct-parser-get-pos, a checkpoint and a session keep
# it), besides the current one and the input's end.  A state kept (96
# bytes): the position, the reader's state (as lex-state) and at-end.

# --: the reader's state kept, at its position
word pos-save
    poss nposs @ 255 band 96 * +
    with p in
        p @ tok-count @ !
        lex-state
        8 for
            p @ r@ 8 * + swap !
        end
        p @ 72 + at-end @ !
        nposs nposs @ 1 + !
    end
end

# pos -- flag: the reader put back at that position (a state kept there)
word pos-restore
    nposs @ 1 - nposs @ 256 -
    with q i lo in
        while i @ 0 >= i @ lo @ > and do
            poss i @ 255 band 96 * +
            with p in
                p @ @ q @ == if
                    p @ 8 + @ p @ 16 + @ p @ 24 + @ p @ 32 + @ p @ 40 + @ p @ 48 + @ p @ 56 + @ p @ 64 + @
                    lex-leave
                    tok-count q @ !
                    at-end p @ 72 + @ !
                    1 ret
                end
            end
            i i @ 1 - !
        end
        0
    end
end

# word-addr word-n pos --: the reader moved to the position
word pos-move
    tok-count @
    with wa wn q old in
        q @ old @ == if
            at-end 0 ! ret
        end
        q @ pos-restore if
            ret
        end
        q @ old @ remaining-count + == if
            at-end 1 ! ret
        end
        ct-tb-n @
        with s in
            wa @ wn @ tb-append ": l2s cannot move to position " tb-append q @ tb-dec
            " (it goes back only to a position kept by ct-parser-get-pos, a checkpoint or a session)" tb-append
            s @ tb-take str-text fail-tok
        end
    end
end

word b-get-pos
    flush-direct pos-save tok-count @ cpush-int
end

word b-set-pos
    cpop-int tok-count @
    with p old in
        "ct-parser-set-pos" p @ pos-move
        old @ cpush-int
    end
end

# -- kind payload: the token last read (nil: none)
word last-token-value
    tok-len @ 0 == if
        7 0 ret
    end
    3 tok-value
end

word b-checkpoint
    flush-direct pos-save
    map-make
    with m in
        m @ "parser-checkpoint" 0 tok-count @ map-sput
        m @ "last" last-token-value map-sput
        8 m @ cpush
    end
end

# word-addr word-n key-addr key-n type-addr type-n -- n: the integer of a
# map's key, the map popped (else an error naming the word and the type)
word cpop-map-int
    with wa wn ka kn ta tn in
        cpop
        with k m in
            k @ 8 == if
                m @ ka @ kn @ map-lookup
                with vk vv vf in
                    vf @ vk @ 0 == and if
                        vv @ ret
                    end
                end
            end
            ct-tb-n @
            with s in
                wa @ wn @ tb-append " expects a " tb-append ta @ tn @ tb-append ", got " tb-append
                k @ kind-text tb-append
                s @ tb-take str-text fail-tok
            end
        end
    end
end

word b-restore
    flush-direct
    "ct-parser-restore" "parser-checkpoint" "ParserCheckpoint" cpop-map-int
    with q in
        q @ tok-count @ remaining-count + > if
            0 cpush-int ret
        end
        "ct-parser-restore" q @ pos-move
        1 cpush-int
    end
end

# Sessions (16 bytes): the id and the position at the start.

word b-session-begin
    flush-direct pos-save
    sess-counter sess-counter @ 1 + !
    sessions nsess @ 16 * +
    dup sess-counter @ !
    8 + tok-count @ !
    nsess nsess @ 1 + !
    map-make
    dup "parser-session" 0 sess-counter @ map-sput
    8 swap cpush
end

# word-addr word-n -- session: the session popped, if it is the innermost
# (0: not)
word cpop-session
    "parser-session" "ParserSession" cpop-map-int
    with id in
        nsess @ 0 == if
            0 ret
        end
        sessions nsess @ 1 - 16 * +
        dup @ id @ != if
            drop 0 ret
        end
        nsess nsess @ 1 - !
    end
end

word b-session-commit
    "ct-parser-session-commit" cpop-session 0 != cpush-int
end

word b-session-rollback
    flush-direct
    "ct-parser-session-rollback" cpop-session
    dup 0 == if
        cpush-int ret
    end
    "ct-parser-session-rollback" rot 8 + @ pos-move
    1 cpush-int
end

# word-addr word-n -- pos: a position popped, inside the input
word cpop-position
    with wa wn in
        cpop
        with k v in
            k @ 0 != if
                ct-tb-n @
                with s in
                    wa @ wn @ tb-append " expects an integer position, got " tb-append k @ kind-text tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            tok-count @ remaining-count +
            with total in
                v @ 0 < v @ total @ > or if
                    ct-tb-n @
                    with s in
                        wa @ wn @ tb-append ": position " tb-append v @ tb-dec
                        " is outside the token stream [0, " tb-append total @ tb-dec "]" tb-append
                        s @ tb-take str-text fail-tok
                    end
                end
            end
            v @
        end
    end
end

# lo hi -- list: the tokens from position lo to hi (the reader left where
# it is)
word tokens-between
    flush-direct
    tok-count @ lex-state at-end @ list-make
    with lo hi tc c e l d mf t n tl ae out in
        "ct-parser-slice" lo @ lo @ tc @ < if pos-move else drop drop drop end
        # (past the tokens before lo)
        while tok-count @ lo @ < do
            token
            tok-len @ 0 == if
                break
            end
        end
        while tok-count @ hi @ < do
            token
            tok-len @ 0 == if
                break
            end
            out @ 3 tok-value list-push
        end
        c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
        tok-count tc @ ! at-end ae @ !
        out @
    end
end

word b-parser-slice
    "ct-parser-slice" cpop-position "ct-parser-slice" cpop-position
    over over > if
        swap
    end
    tokens-between 2 swap cpush
end

word b-parser-tail
    tok-count @ dup remaining-count + tokens-between 2 swap cpush
end

word b-unregister-opener
    cpop
    with k v in
        k @ 1 != if 1 else v @ @ 0 == end if
            "ct-parser-unregister-block-opener: name must be a non-empty string" fail-tok
        end
    end
end

# ---- Macro context ----------------------------------------------------------

# entry --: a macro starts: its name, definition and call site (the token)
word ctx-push
    map-make
    with e m in
        m @ "macro" 1 e @ @ e @ 8 + @ ct-str map-sput
        m @ "definition-origin" e @ def-origin map-sput
        m @ "call-site" 8 tok-value token-origin-map map-sput
        macro-ctx nctx @ 8 * + m @ !
        nctx nctx @ 1 + !
    end
end

word b-macro-context
    nctx @ 0 == if
        "ct-macro-context is only available while a macro body runs" fail-tok
    end
    list-make map-make
    with tr out in
        nctx @ for
            tr @ 8 macro-ctx nctx @ r@ - 8 * + @ list-push
        end
        macro-ctx nctx @ 1 - 8 * + @
        with cc in
            out @ "macro" cc @ "macro" map-lookup drop map-sput
            out @ "definition-origin" cc @ "definition-origin" map-lookup drop map-sput
            out @ "call-site" cc @ "call-site" map-lookup drop map-sput
        end
        out @ "expansion-trace" 2 tr @ map-sput
        8 out @ cpush
    end
end

# ---- The tokenizer's separators ---------------------------------------------
#
# As l2c's: tokens of their own wherever they are (by default ( ) { } ; , [
# ]), tried longest first.  nseps -1: the default ones.

# -- n: the length of the separator at the input (0: none)
word sep-len
    nseps @ 0 < if
        peek single? ret
    end
    nseps @ for
        sep-order nseps @ r@ - 8 * + @ str-text
        with a n in
            cur @ n @ + src-end @ <= if
                cur @ a @ n @ mem= if
                    n @ ret
                end
            end
        end
    end
    0
end

# -- list: the separators, as set
word seps-list
    list-make
    nseps @ 0 < if
        dup 1 "(" ct-str list-push dup 1 ")" ct-str list-push
        dup 1 "{" ct-str list-push dup 1 "}" ct-str list-push
        dup 1 ";" ct-str list-push dup 1 "," ct-str list-push
        dup 1 "[" ct-str list-push dup 1 "]" ct-str list-push
        ret
    end
    nseps @ for
        dup 1 seps nseps @ r@ - 8 * + @ list-push
    end
end

word b-tokenizer-get-config
    map-make
    dup "separators" 2 seps-list map-sput
    8 swap cpush
end

# addr n --: ct-tokenizer-set-config's error
word tsc-fail
    with a n in
        ct-tb-n @
        with s in
            "ct-tokenizer-set-config: " tb-append a @ n @ tb-append
            s @ tb-take str-text fail-tok
        end
    end
end

word b-tokenizer-set-config
    cpop
    with k m in
        k @ 8 != if
            ct-tb-n @
            with s in
                "expected a map, got " tb-append k @ kind-text tb-append
                s @ tb-take str-text tsc-fail
            end
        end
        m @ @ @ for
            m @ @ m @ @ @ r@ - list-at val@
            with yk yv in
                yk @ 1 == if yv @ str-text "separators" s= else 0 end not if
                    ct-tb-n @
                    with s in
                        "unknown key '" tb-append yk @ 1 == if yv @ str-text tb-append end "'" tb-append
                        s @ tb-take str-text tsc-fail
                    end
                end
            end
        end
        m @ "separators" map-lookup not if
            drop drop "missing required key 'separators'" tsc-fail
        end
        with lk lv in
            lk @ 2 != if
                ct-tb-n @
                with s in
                    "'separators' must be a list of strings, got " tb-append lk @ kind-text tb-append
                    s @ tb-take str-text tsc-fail
                end
            end
            0
            with cnt in
                lv @ @ for
                    lv @ lv @ @ r@ - list-at val@
                    lv @ @ r@ -
                    with ik iv idx in
                        ik @ 1 != if 1 else iv @ @ 0 == end if
                            ct-tb-n @
                            with s in
                                "separator " tb-append idx @ tb-dec " must be a non-empty string" tb-append
                                s @ tb-take str-text tsc-fail
                            end
                        end
                        iv @ str-text
                        with a n in
                            n @ for
                                a @ n @ + r@ - c@
                                dup 32 <= over '"' == or over '\'' == or over '`' == or swap '#' == or if
                                    ct-tb-n @
                                    with s in
                                        "separator '" tb-append a @ n @ tb-append
                                        "' may not contain white space or any of \" ' ` #" tb-append
                                        s @ tb-take str-text tsc-fail
                                    end
                                end
                            end
                            0
                            with seen in
                                cnt @ for
                                    seps cnt @ r@ - 8 * + @ str-text a @ n @ s= if
                                        seen 1 !
                                    end
                                end
                                seen @ not if
                                    seps cnt @ 8 * + iv @ !
                                    cnt cnt @ 1 + !
                                end
                            end
                        end
                    end
                end
                nseps cnt @ !
                # (tried longest first: a stable sort)
                seps sep-order cnt @ 8 * copy-bytes
                1
                with i in
                    while i @ cnt @ < do
                        i @
                        with j in
                            while j @ 0 > if
                                sep-order j @ 1 - 8 * + @ @ sep-order j @ 8 * + @ @ <
                            else
                                0
                            end
                            do
                                sep-order j @ 1 - 8 * + @ sep-order j @ 8 * + @
                                sep-order j @ 1 - 8 * + swap ! sep-order j @ 8 * + swap !
                                j j @ 1 - !
                            end
                        end
                        i i @ 1 + !
                    end
                end
            end
        end
    end
end

# ct-tokenizer-run [*, text | path] -> [* | tokens]
word b-tokenizer-run
    "ct-tokenizer-run" cpop-string-for "ct-tokenizer-run" cpop-string-for
    tok-count @ lex-state list-make
    with path txt tc c e l d mf t n tl out in
        txt @ str-text over + cur rot ! src-end swap ! lineno 1 ! mfloor mdepth @ !
        begin
            token
            tok-len @ 0 == if
                break
            end
            3 tok-value
            with tv in
                tv @ 48 + txt @ str-text drop path @ tok @ txt @ str-text drop - dup tok-len @ + text-origin !
                tv @ 32 + 0 !
                out @ 3 tv @ list-push
            end
        again
        c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
        tok-count tc @ !
        2 out @ cpush
    end
end

# __meta-runtime-source [* | name] -> [*, source | length] ("" 0: none)
word b-meta-source
    "meta-runtime-get-source" cpop-string-for str-text find-name
    with e in
        e @ 0 != if
            e @ def-has-code? if
                e @ def-source
                dup if
                    1 over cpush @ cpush-int ret
                end
                drop
            end
        end
        1 "" ct-str cpush 0 cpush-int
    end
end

# ---- l2c's run-time checks (--check-rstack, --check-dstack, --stack-guard,
# --crash-handler): its routines, as l2c writes them

word rt-guard-page
    "__l2_guard_page:\n    add rdi, 4095\n    and rdi, -4096\n    mov rsi, 4096\n    xor edx, edx\n    mov rax, 10\n    syscall\n    ret\n" type
end

word rt-crash-install-plain
    "__l2_install_crash_handler:\n    lea rax, [rel __l2_crash_stack]\n    lea rcx, [rel dstack_top]\n    mov [rax], rcx\n    sub rsp, 24\n    mov [rsp], rax\n    mov qword [rsp + 8], 0\n    mov qword [rsp + 16], 16384\n    mov rdi, rsp\n    xor esi, esi\n    mov rax, 131\n    syscall\n    add rsp, 24\n    sub rsp, 32\n    lea rax, [rel __l2_crash]\n    mov [rsp], rax\n    mov rax, 0x8C000004\n    mov [rsp + 8], rax\n    lea rax, [rel __l2_crash_restorer]\n    mov [rsp + 16], rax\n    mov qword [rsp + 24], 0\n    mov rdi, 4\n    mov rsi, rsp\n    xor edx, edx\n    mov r10, 8\n    mov rax, 13\n    syscall\n    mov rdi, 7\n    mov rsi, rsp\n    xor edx, edx\n    mov r10, 8\n    mov rax, 13\n    syscall\n    mov rdi, 8\n    mov rsi, rsp\n    xor edx, edx\n    mov r10, 8\n    mov rax, 13\n    syscall\n    mov rdi, 11\n    mov rsi, rsp\n    xor edx, edx\n    mov r10, 8\n    mov rax, 13\n    syscall\n    add rsp, 32\n    ret\n__l2_crash_restorer:\n    mov rax, 15\n    syscall\n" type
end

word rt-crash-install-guarded
    "__l2_install_crash_handler:\n    lea rax, [rel __l2_crash_stack]\n    lea rcx, [rel dstack_top]\n    mov [rax], rcx\n    lea rcx, [rel dstack_guard]\n    mov [rax + 16], rcx\n    add rcx, 8192\n    mov [rax + 24], rcx\n    lea rcx, [rel rstack_guard]\n    mov [rax + 32], rcx\n    add rcx, 8192\n    mov [rax + 40], rcx\n    sub rsp, 24\n    mov [rsp], rax\n    mov qword [rsp + 8], 0\n    mov qword [rsp + 16], 16384\n    mov rdi, rsp\n    xor esi, esi\n    mov rax, 131\n    syscall\n    add rsp, 24\n    sub rsp, 32\n    lea rax, [rel __l2_crash]\n    mov [rsp], rax\n    mov rax, 0x8C000004\n    mov [rsp + 8], rax\n    lea rax, [rel __l2_crash_restorer]\n    mov [rsp + 16], rax\n    mov qword [rsp + 24], 0\n    mov rdi, 4\n    mov rsi, rsp\n    xor edx, edx\n    mov r10, 8\n    mov rax, 13\n    syscall\n    mov rdi, 7\n    mov rsi, rsp\n    xor edx, edx\n    mov r10, 8\n    mov rax, 13\n    syscall\n    mov rdi, 8\n    mov rsi, rsp\n    xor edx, edx\n    mov r10, 8\n    mov rax, 13\n    syscall\n    mov rdi, 11\n    mov rsi, rsp\n    xor edx, edx\n    mov r10, 8\n    mov rax, 13\n    syscall\n    add rsp, 32\n    ret\n__l2_crash_restorer:\n    mov rax, 15\n    syscall\n" type
end

word rt-crash-handler
    "__l2_crash:\n    mov r14, rdi\n    mov r15, rsi\n    mov rbx, rdx\n    sub rsp, 24\n    xor edi, edi\n    mov rsi, rsp\n    mov rax, 131\n    syscall\n    pop rax\n    add rsp, 16\n    push rax\n    lea rsi, [rel __l2_crash_s_error]\n    mov rdx, 7\n    call __l2_crash_write\n    lea rsi, [rel __l2_crash_s_signal]\n    mov rdx, 6\n    cmp r14, 11\n    jne .not_segv\n    lea rsi, [rel __l2_crash_s_segv]\n    mov rdx, 18\n.not_segv:\n    cmp r14, 7\n    jne .not_bus\n    lea rsi, [rel __l2_crash_s_bus]\n    mov rdx, 9\n.not_bus:\n    cmp r14, 8\n    jne .not_fpe\n    lea rsi, [rel __l2_crash_s_fpe]\n    mov rdx, 16\n.not_fpe:\n    cmp r14, 4\n    jne .not_ill\n    lea rsi, [rel __l2_crash_s_ill]\n    mov rdx, 19\n.not_ill:\n    call __l2_crash_write\n    mov r9, [rsp]\n    test r9, r9\n    jz .classified\n    cmp r14, 11\n    jne .classified\n    mov r8, [r15 + 16]\n    cmp r8, [r9 + 16]\n    jb .not_dstack\n    cmp r8, [r9 + 24]\n    jae .not_dstack\n    lea rsi, [rel __l2_crash_s_doverflow]\n    mov rdx, 22\n    call __l2_crash_write\n    jmp .classified\n.not_dstack:\n    cmp r8, [r9 + 32]\n    jb .classified\n    cmp r8, [r9 + 40]\n    jae .classified\n    lea rsi, [rel __l2_crash_s_roverflow]\n    mov rdx, 48\n    call __l2_crash_write\n.classified:\n    mov r8, [rbx + 168]\n    call __l2_crash_word\n    test rdx, rdx\n    jz .backtrace\n    push rsi\n    push rdx\n    lea rsi, [rel __l2_crash_s_in]\n    mov rdx, 9\n    call __l2_crash_write\n    pop rdx\n    pop rsi\n    call __l2_crash_write\n.backtrace:\n    mov r12, [rbx + 160]\n    mov r13, 32\n    mov r9, [rsp]\n    test r9, r9\n    jz .bounded\n    mov rax, [r9 + 48]\n    test rax, rax\n    jz .bounded\n    sub rax, r12\n    shr rax, 3\n    cmp rax, r13\n    cmovb r13, rax\n.bounded:\n    xor ebp, ebp\n.scan:\n    test r13, r13\n    jz .depth\n    cmp rbp, 8\n    jae .depth\n    mov r8, [r12]\n    call __l2_crash_word\n    test rdx, rdx\n    jz .next\n    push rsi\n    push rdx\n    lea rsi, [rel __l2_crash_s_from]\n    mov rdx, 15\n    call __l2_crash_write\n    pop rdx\n    pop rsi\n    call __l2_crash_write\n    inc rbp\n.next:\n    add r12, 8\n    dec r13\n    jmp .scan\n.depth:\n    mov r9, [rsp]\n    test r9, r9\n    jz .no_depth\n    mov rax, [r9]\n    test rax, rax\n    jz .no_depth\n    mov rcx, [rbx + 72]\n    cmp rcx, [r9 + 8]\n    jb .no_depth\n    lea rdx, [rax + 8192]\n    cmp rcx, rdx\n    ja .no_depth\n    sub rax, rcx\n    sar rax, 3\n    push rax\n    lea rsi, [rel __l2_crash_s_depth]\n    mov rdx, 13\n    call __l2_crash_write\n    pop rax\n    call __l2_crash_num\n    lea rsi, [rel __l2_crash_s_cells]\n    mov rdx, 7\n    call __l2_crash_write\n    jmp .exit\n.no_depth:\n    lea rsi, [rel __l2_crash_s_cells + 6]\n    mov rdx, 1\n    call __l2_crash_write\n.exit:\n    mov rdi, r14\n    add rdi, 128\n    mov rax, 231\n    syscall\n__l2_crash_write:\n    mov rax, 1\n    mov rdi, 2\n    syscall\n    ret\n__l2_crash_word:\n    xor edx, edx\n    lea r9, [rel __l2_text_end]\n    cmp r8, r9\n    jae .done\n    lea r10, [rel __l2_crash_words]\n    mov rcx, [r10]\n    add r10, 8\n.loop:\n    test rcx, rcx\n    jz .done\n    cmp r8, [r10]\n    jb .done\n    mov rsi, [r10 + 8]\n    mov rdx, [r10 + 16]\n    add r10, 24\n    dec rcx\n    jmp .loop\n.done:\n    ret\n__l2_crash_num:\n    sub rsp, 32\n    lea rsi, [rsp + 32]\n    xor ecx, ecx\n    mov r9, rax\n    test rax, rax\n    jns .positive\n    neg rax\n.positive:\n    mov r10, 10\n.digit:\n    xor edx, edx\n    div r10\n    add dl, 48\n    dec rsi\n    mov [rsi], dl\n    inc rcx\n    test rax, rax\n    jnz .digit\n    test r9, r9\n    jns .write\n    dec rsi\n    mov byte [rsi], 45\n    inc rcx\n.write:\n    mov rdx, rcx\n    call __l2_crash_write\n    add rsp, 32\n    ret\n" type
end

word rt-dstack-fail
    "__l2_dstack_fail:\n    mov rax, 1\n    mov rdi, 2\n    lea rsi, [rel __l2_dstack_msg]\n    mov rdx, 37\n    syscall\n    pop rsi\n    mov rdx, rsi\n.scan:\n    cmp byte [rdx], 10\n    je .found\n    inc rdx\n    jmp .scan\n.found:\n    sub rdx, rsi\n    inc rdx\n    mov rax, 1\n    mov rdi, 2\n    syscall\n    mov rax, 231\n    mov rdi, 134\n    syscall\n__l2_dstack_msg:\n    db 101, 114, 114, 111, 114, 58, 32, 100, 97, 116, 97, 32, 115, 116, 97, 99, 107, 32, 117, 110, 100, 101, 114, 102, 108, 111, 119, 32, 105, 110, 32, 119, 111, 114, 100, 58, 32\n" type
end

word rt-crash-messages
    "align 8\n__l2_crash_s_error: db 101, 114, 114, 111, 114, 58, 32\n__l2_crash_s_signal: db 115, 105, 103, 110, 97, 108\n__l2_crash_s_segv: db 115, 101, 103, 109, 101, 110, 116, 97, 116, 105, 111, 110, 32, 102, 97, 117, 108, 116\n__l2_crash_s_bus: db 98, 117, 115, 32, 101, 114, 114, 111, 114\n__l2_crash_s_fpe: db 97, 114, 105, 116, 104, 109, 101, 116, 105, 99, 32, 101, 114, 114, 111, 114\n__l2_crash_s_ill: db 105, 108, 108, 101, 103, 97, 108, 32, 105, 110, 115, 116, 114, 117, 99, 116, 105, 111, 110\n__l2_crash_s_doverflow: db 32, 40, 100, 97, 116, 97, 32, 115, 116, 97, 99, 107, 32, 111, 118, 101, 114, 102, 108, 111, 119, 41\n__l2_crash_s_roverflow: db 32, 40, 114, 101, 116, 117, 114, 110, 32, 115, 116, 97, 99, 107, 32, 111, 118, 101, 114, 102, 108, 111, 119, 32, 111, 114, 32, 100, 97, 116, 97, 32, 115, 116, 97, 99, 107, 32, 117, 110, 100, 101, 114, 102, 108, 111, 119, 41\n__l2_crash_s_in: db 32, 105, 110, 32, 119, 111, 114, 100, 32\n__l2_crash_s_from: db 10, 32, 32, 99, 97, 108, 108, 101, 100, 32, 102, 114, 111, 109, 32\n__l2_crash_s_depth: db 10, 100, 97, 116, 97, 32, 115, 116, 97, 99, 107, 58, 32\n__l2_crash_s_cells: db 32, 99, 101, 108, 108, 115, 10\nalign 8\n" type
end

word rt-rstack-fail
    "__l2_rstack_fail:\n    mov rax, 1\n    mov rdi, 2\n    lea rsi, [rel __l2_rstack_msg]\n    mov rdx, 37\n    syscall\n    pop rsi\n    mov rdx, rsi\n.scan:\n    cmp byte [rdx], 10\n    je .found\n    inc rdx\n    jmp .scan\n.found:\n    sub rdx, rsi\n    inc rdx\n    mov rax, 1\n    mov rdi, 2\n    syscall\n    mov rax, 231\n    mov rdi, 134\n    syscall\n__l2_rstack_msg:\n    db 101,114,114,111,114,58,32,114,101,116,117,114,110,32,115,116,97,99,107,32,99,104,97,110,103,101,100,32,98,121,32,119,111,114,100,58,32\n" type
end

# ---- l2c's options for checks at run time and for eval ----------------------

# addr n --: an option starting with --
word long-option
    with a n in
        a @ n @ long-option? not if
            ct-tb-n @
            with s in
                "unknown option: " tb-append a @ n @ tb-append " (l2s --help lists them)" tb-append
                ct-tb s @ + ct-tb-n @ s @ - die
            end
        end
    end
end

# addr n -- flag: an option of l2c's taking a value (the next argument)
word value-option?
    with a n in
        a @ n @ "--error-limit" s= a @ n @ "--ct-max-depth" s= or
        a @ n @ "--macro-expansion-limit" s= or
        a @ n @ "--stack-size" s= or a @ n @ "--rstack-size" s= or
        a @ n @ "--verbose" s= or a @ n @ "--temp-dir" s= or
        a @ n @ "--ct-time-limit" s= or a @ n @ "--ct-memory-limit" s= or
        a @ n @ "--max-expansions" s= or a @ n @ "--explain" s= or a @ n @ "--ct-argv" s= or
        a @ n @ "--diagnostics-format" s= or
    end
end

# addr n -- value: an option's value, a count (0 or more)
word option-count
    tok @ tok-len @
    with a n ot on in
        tok a @ ! tok-len n @ !
        parse-number
        tok ot @ ! tok-len on @ !
        over 0 >= and not if
            ct-tb-n @
            with s in
                "expected a count, got '" tb-append a @ n @ tb-append "'" tb-append
                ct-tb s @ + ct-tb-n @ s @ - die
            end
        end
    end
end

# opt-addr opt-n value-addr value-n --: an option's value taken
word long-value
    with oa on va vn in
        oa @ on @ "--explain" s= if va @ vn @ explain end
        oa @ on @ "-W" s= if va @ vn @ warn-option ret end
        oa @ on @ "--diagnostics-format" s= if
            va @ vn @ "text" s= if opt-dfmt 0 ! ret end
            va @ vn @ "json" s= if opt-dfmt 1 ! ret end
            va @ vn @ "sarif" s= if opt-dfmt 2 ! ret end
            ct-tb-n @
            with s in
                "argument --diagnostics-format: invalid choice: '" tb-append va @ vn @ tb-append
                "' (choose from 'text', 'json', 'sarif')" tb-append
                ct-tb s @ + ct-tb-n @ s @ - die
            end
        end
        oa @ on @ "--error-limit" s= if va @ vn @ option-count dg-max swap ! ret end
        oa @ on @ "--ct-max-depth" s= if va @ vn @ option-count opt-ctdepth swap ! ret end
        oa @ on @ "--macro-expansion-limit" s= if va @ vn @ option-count exp-limit swap ! ret end
        oa @ on @ "--stack-size" s= if va @ vn @ option-count opt-dsz swap ! ret end
        oa @ on @ "--rstack-size" s= if va @ vn @ option-count opt-rsz swap ! ret end
        # (--verbose, --temp-dir, the time and memory limits and the budget
        # of expansions: l2c's, taken and ignored)
    end
end

# addr n -- flag: an option starting with -- set, if l2s takes it
word long-option?
    with a n in
        # (--NAME=VALUE: an option taking a value)
        0
        with i in
            while i @ n @ < if a @ i @ + c@ '=' != else 0 end do i i @ 1 + ! end
            i @ n @ < if
                a @ i @ value-option? if
                    a @ i @ a @ i @ + 1 + n @ i @ - 1 - long-value 1 ret
                end
            end
        end
        a @ n @ "--version" s= if
            1 "l2 selfhost (l2s)\n" sys-write drop 0 exit
        end
        a @ n @ "--check" s= if opt-noart 1 ! 1 ret end
        a @ n @ "--lint" s= if warn-redef 1 ! lint-on 255 ! 1 ret end
        a @ n @ "--check-references" s= if opt-chkref 1 ! 1 ret end
        a @ n @ "--Werror" s= if opt-werror 1 ! 1 ret end
        a @ n @ "--script" s= if opt-noart 1 ! opt-ctmain 1 ! 1 ret end
        a @ n @ "--emit-tokens" s= if opt-tokens 1 ! 1 ret end
        a @ n @ "--no-events" s= if events-off 1 ! 1 ret end
        a @ n @ "--strip" s= a @ n @ "--small" s= or if opt-strip 1 ! 1 ret end
        a @ n @ "--check-rstack" s= if opt-rs 1 ! 1 ret end
        a @ n @ "--check-dstack" s= if opt-ds 1 ! 1 ret end
        a @ n @ "--stack-guard" s= if opt-sg 1 ! 1 ret end
        a @ n @ "--crash-handler" s= if opt-ch 1 ! 1 ret end
        a @ n @ "--source-embed" s= if opt-se 1 ! 1 ret end
        a @ n @ "--word-table" s= if opt-wt 1 ! 1 ret end
        a @ n @ "--c-abi" s= a @ n @ "--sysv-wrappers" s= or if opt-cabi 1 ! 1 ret end
        a @ n @ "--no-artifact" s= if opt-noart 1 ! 1 ret end
        a @ n @ "--ct-run-main" s= if opt-ctmain 1 ! 1 ret end
        a @ n @ "--leak-check" s= if opt-leak 1 ! 1 ret end
        a @ n @ "--emit-asm" s= if opt-asm 1 ! 1 ret end
        a @ n @ "--run" s= if opt-run 1 ! 1 ret end
        a @ n @ "--help" s= if usage end
        # (l2c's optimizer and cache, which l2s does without)
        a @ n @ "--no-dce" s= if no-dce 1 ! 1 ret end
        a @ n @ "--no-cache" s= a @ n @ "--no-auto-inline" s= or if
            1 ret
        end
        a @ n @ "--fast-build" s= if opt-nofx 1 ! opt-noext 1 ! 1 ret end
        a @ n @ "--no-peephole" s= a @ n @ "--no-folding" s= or a @ n @ "--no-loop-unroll" s= or
        a @ n @ "--no-string-dedup" s= or a @ n @ "--no-asm-opt" s= or a @ n @ "--force" s= or
        a @ n @ "--align" s= or a @ n @ "--no-events-json" s= or if
            1 ret
        end
        a @ n @ "--no-stack-check" s= if opt-nofx 1 ! 1 ret end
        a @ n @ "--no-extern-type-check" s= if opt-noext 1 ! 1 ret end
        0
    end
end

# addr n -- in: the inputs a stack effect's side counts (-1: "...")
word fx-side-count
    0
    with s n c in
        0
        with i in
            while i @ 2 + n @ < do
                s @ i @ + 3 "..." s= if
                    -1 ret
                end
                i i @ 1 + !
            end
        end
        0 0
        with st i in
            while i @ n @ <= do
                i @ n @ == if 1 else s @ i @ + c@ dup ',' == swap '|' == or end if
                    st @ i @
                    with x y in
                        while x @ y @ < if s @ x @ + c@ 32 <= else 0 end do
                            x x @ 1 + !
                        end
                        while y @ x @ > if s @ y @ + 1 - c@ 32 <= else 0 end do
                            y y @ 1 - !
                        end
                        y @ x @ > if
                            y @ x @ - 1 == if s @ x @ + c@ '*' == else 0 end not if
                                c c @ 1 + !
                            end
                        end
                    end
                    st i @ 1 + !
                end
                i i @ 1 + !
            end
        end
        c @
    end
end

# addr n -- in found: the inputs of a stack effect written in a line's
# comment (after its first #), its sides in brackets around ->
word fx-comment-line
    with s n in
        0
        with h in
            while h @ n @ < if s @ h @ + c@ '#' != else 0 end do
                h h @ 1 + !
            end
            h @ n @ >= if
                0 0 ret
            end
            h @ 1 +
            with p in
                while p @ n @ < do
                    s @ p @ + c@ '[' == if
                        p @ 1 +
                        with cl in
                            while cl @ n @ < if s @ cl @ + c@ ']' != else 0 end do
                                cl cl @ 1 + !
                            end
                            cl @ n @ >= if
                                0 0 ret
                            end
                            cl @ 1 +
                            with q in
                                while q @ n @ < if s @ q @ + c@ 32 <= else 0 end do
                                    q q @ 1 + !
                                end
                                q @ 2 + n @ <= if s @ q @ + 2 "->" s= else 0 end if
                                    q q @ 2 + !
                                    while q @ n @ < if s @ q @ + c@ 32 <= else 0 end do
                                        q q @ 1 + !
                                    end
                                    q @ n @ < if s @ q @ + c@ '[' == else 0 end if
                                        q @ 1 +
                                        with c2 in
                                            while c2 @ n @ < if s @ c2 @ + c@ ']' != else 0 end do
                                                c2 c2 @ 1 + !
                                            end
                                            c2 @ n @ < if
                                                s @ p @ + 1 + cl @ p @ - 1 - fx-side-count 1 ret
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    p p @ 1 + !
                end
            end
        end
        0 0
    end
end

# addr n -- flag: a line of definition modifiers (inline, preserve,
# runtime, priority N)
word fx-modifier-line?
    0 0
    with s n i items in
        while i @ n @ < if s @ i @ + c@ 32 <= else 0 end do
            i i @ 1 + !
        end
        while i @ n @ < do
            0
            with m in
                s @ i @ + n @ i @ - "inline" text-starts? if i i @ 6 + ! m 1 ! end
                m @ not if s @ i @ + n @ i @ - "preserve" text-starts? if i i @ 8 + ! m 1 ! end end
                m @ not if s @ i @ + n @ i @ - "runtime" text-starts? if i i @ 7 + ! m 1 ! end end
                m @ not if
                    s @ i @ + n @ i @ - "priority" text-starts? if
                        i @ 8 +
                        with j in
                            j @ n @ >= if 1 else s @ j @ + c@ 32 > end if
                                0 ret
                            end
                            while j @ n @ < if s @ j @ + c@ 32 <= else 0 end do
                                j j @ 1 + !
                            end
                            j @ n @ < if s @ j @ + c@ '-' == else 0 end if
                                j j @ 1 + !
                            end
                            j @ n @ >= if 1 else s @ j @ + c@ dup '0' < swap '9' > or end if
                                0 ret
                            end
                            while j @ n @ < if s @ j @ + c@ dup '0' >= swap '9' <= and else 0 end do
                                j j @ 1 + !
                            end
                            i j @ !
                        end
                        m 1 !
                    end
                end
                m @ not if
                    0 ret
                end
            end
            items items @ 1 + !
            while i @ n @ < if s @ i @ + c@ 32 <= else 0 end do
                i i @ 1 + !
            end
        end
        items @ 0 >
    end
end

# addr n p-addr p-n -- flag: the text starts with p
word text-starts?
    with a n pa pn in
        pn @ n @ > if
            0 ret
        end
        a @ pn @ pa @ pn @ s=
    end
end

# addr n -- flag: a "#NAME [" header line
word fx-header-line?
    with s n in
        0
        with h in
            while h @ n @ < if s @ h @ + c@ '#' != else 0 end do
                h h @ 1 + !
            end
            h @ n @ >= if
                0 ret
            end
            h @ 1 + dup
            with q ns in
                while q @ n @ < if s @ q @ + c@ dup 32 > over '#' != and swap '[' != and else 0 end do
                    q q @ 1 + !
                end
                q @ ns @ == q @ n @ >= or if
                    0 ret
                end
                s @ q @ + c@ dup 32 != swap 9 != and if
                    0 ret
                end
                while q @ n @ < if s @ q @ + c@ dup 32 == swap 9 == or else 0 end do
                    q q @ 1 + !
                end
                q @ n @ < if s @ q @ + c@ '[' == else 0 end
            end
        end
    end
end

# kw -- needs: the inputs of the definition the keyword at kw starts, from
# its effect comment (on its line or in the comment block above; 0: none)
word fx-needs
    file @
    with kw f in
        f @ 0 == if
            0 ret
        end
        f @ 40 + @ f @ 32 + @
        with lo hi in
            kw @ lo @ < kw @ hi @ >= or if
                0 ret
            end
            41 16 * ct-alloc 0 kw @ kw @
            with ls cnt st en in
                while st @ lo @ > if st @ 1 - c@ '\n' != else 0 end do
                    st st @ 1 - !
                end
                while en @ hi @ < if en @ c@ '\n' != else 0 end do
                    en en @ 1 + !
                end
                ls @ st @ ! ls @ 8 + en @ st @ - ! cnt 1 !
                st @ 1
                with cline go in
                    while go @ if cline @ lo @ > cnt @ 40 < and else 0 end do
                        cline @ 1 - dup
                        with pe ps in
                            while ps @ lo @ > if ps @ 1 - c@ '\n' != else 0 end do
                                ps ps @ 1 - !
                            end
                            ps @
                            with t in
                                while t @ pe @ < if t @ c@ 32 <= else 0 end do
                                    t t @ 1 + !
                                end
                                t @ pe @ >= if 1 else t @ c@ '#' != end if
                                    cnt @ 1 == if ps @ pe @ ps @ - fx-modifier-line? else 0 end not if
                                        go 0 !
                                    end
                                end
                                go @ if
                                    ls @ cnt @ 16 * + ps @ ! ls @ cnt @ 16 * + 8 + pe @ ps @ - !
                                    cnt cnt @ 1 + !
                                    cline ps @ !
                                end
                            end
                        end
                    end
                end
                2 for
                    r@ 2 ==
                    with hdr in
                        cnt @ for
                            ls @ cnt @ r@ - 16 * +
                            dup @ swap 8 + @
                            with a n in
                                hdr @ if a @ n @ fx-header-line? else 1 end if
                                    a @ n @ fx-comment-line if
                                        dup 0 < if drop 0 end
                                        ret
                                    end
                                    drop
                                end
                            end
                        end
                    end
                end
                0
            end
        end
    end
end

# The checks at a word's start and its returns.

# entry --: a word's checks on entry (its label written; kw-addr is where
# its name is in the source)
word checks-enter
    with e in
        e @ @ e @ 8 + @ "_start" s= if
            ret
        end
        opt-rs @ if
            "    push r13" say
            rs-on 1 !
            rs-lab new-label !
        end
        opt-ds @ if
            kw-addr @ fx-needs
            dup 0 > if
                "    lea rax, [r12 + " type 8 * 1 - put-dec "]" say
            else
                drop "    lea rax, [r12 - 1]" say
            end
            "    lea rcx, [rel dstack_top]" say
            "    sub rax, rcx" say
            "    cmp rax, 8388608" say
            ds-lab new-label !
            "    jb L2DS" type ds-lab @ put-dec nl
            ds-on 1 !
        end
    end
end

# --: a return from the word (with --check-rstack, its return stack checked)
word checks-ret
    rs-on @ if
        "    cmp r13, [rsp]" say
        "    jne L2RS" type rs-lab @ put-dec nl
        "    lea rsp, [rsp + 8]" say
    end
end

# entry --: after the word: where its failed checks go
word checks-leave
    with e in
        rs-on @ if
            "L2RS" type rs-lab @ put-dec ":" say
            "    call __l2_rstack_fail" say
            e @ put-name-db
            rs-on 0 ! rs-used 1 !
        end
        ds-on @ if
            "L2DS" type ds-lab @ put-dec ":" say
            "    call __l2_dstack_fail" say
            e @ put-name-db
            ds-on 0 !
        end
    end
end

# entry --: "db" the name's bytes and 10
word put-name-db
    "    db " type
    dup @ swap 8 + @
    with a n in
        n @ for
            a @ n @ + r@ - c@ put-dec "," type
        end
    end
    "10" say
end

# --: the routines of the checks, in the program's text
word put-check-routines
    rs-used @ if
        rt-rstack-fail
    end
    # (a library's words check their stacks too; the rest is a program's)
    opt-lib @ if
        opt-ds @ if
            rt-dstack-fail
        end
        ret
    end
    opt-sg @ if
        rt-guard-page
    end
    opt-ds @ if
        rt-dstack-fail
    end
    opt-ch @ if
        opt-sg @ if rt-crash-install-guarded else rt-crash-install-plain end
        rt-crash-handler
    end
    opt-sg @ opt-ch @ or opt-ds @ or if
        "__l2_text_end:" say
    end
end

# --: at the start: the guard pages and the crash handler installed
word put-start-checks
    opt-sg @ if
        "    lea rdi, [rel dstack_guard]" say
        "    call __l2_guard_page" say
        "    lea rdi, [rel rstack_guard]" say
        "    call __l2_guard_page" say
    end
    opt-ch @ if
        "    call __l2_install_crash_handler" say
    end
end

# entry -- addr n: the text of the label written for the definition
word label-text
    obuf @ swap 88 + @ +
    0
    with p n in
        while p @ n @ + c@ ':' != do
            n n @ 1 + !
        end
        p @ n @
    end
end

# -- arr n: the entries with code (their labels written), in the order of
# their code
word coded-entries
    nwords @ 8 * ct-alloc 0
    with arr n in
        nwords @ for
            nwords @ r@ - 128 * dict +
            dup 88 + @ 0 >= if
                arr @ n @ 8 * + swap !
                n n @ 1 + !
            else
                drop
            end
        end
        # (their code's order is their labels' order in the output)
        1
        with i in
            while i @ n @ < do
                i @
                with j in
                    while j @ 0 > if arr @ j @ 1 - 8 * + @ 88 + @ arr @ j @ 8 * + @ 88 + @ > else 0 end do
                        arr @ j @ 1 - 8 * + @ arr @ j @ 8 * + @
                        arr @ j @ 1 - 8 * + swap ! arr @ j @ 8 * + swap !
                        j j @ 1 - !
                    end
                end
                i i @ 1 + !
            end
        end
        arr @ n @
    end
end

# --: the crash handler's messages and its table of the words' code
# (their labels, in order, and names)
word put-crash-data
    rt-crash-messages
    coded-entries
    0
    with arr n0 n in
        # (_start is last, its own)
        n0 @ for
            arr @ n0 @ r@ - 8 * + @
            with e in
                e @ @ e @ 8 + @ "_start" s= not if
                    arr @ n @ 8 * + e @ !
                    n n @ 1 + !
                end
            end
        end
        "__l2_crash_words:" say
        "    dq " type n @ 1 + put-dec nl
        n @ for
            n @ r@ -
            with i in
                "    dq " type arr @ i @ 8 * + @ label-text type ", __l2_crash_n" type i @ put-dec
                ", " type arr @ i @ 8 * + @ 8 + @ put-dec nl
            end
        end
        "    dq _start, __l2_crash_n" type n @ put-dec ", 6" say
        n @ for
            n @ r@ -
            with i in
                "__l2_crash_n" type i @ put-dec ": " type
                arr @ i @ 8 * + @ dup @ swap 8 + @ put-db-bytes
            end
        end
        "__l2_crash_n" type n @ put-dec ": " type "_start" put-db-bytes
    end
end

# addr n --: "db" the bytes
word put-db-bytes
    "db " type
    with a n in
        n @ for
            a @ n @ + r@ - c@ put-dec
            r@ 1 > if
                ", " type
            end
        end
    end
    nl
end

# -- arr n: the definitions in force (one of each name, not _start), by name
word live-entries
    nwords @ 8 * ct-alloc 0
    with arr n in
        nwords @ for
            nwords @ r@ - 128 * dict +
            with e in
                e @ 80 + @ e @ @ e @ 8 + @ "_start" s= not and if
                    arr @ n @ 8 * + e @ !
                    n n @ 1 + !
                end
            end
        end
        1
        with j in
            while j @ n @ < do
                j @
                with m in
                    while m @ 0 > if
                        arr @ m @ 8 * + @ dup @ swap 8 + @
                        arr @ m @ 1 - 8 * + @ dup @ swap 8 + @
                        text<
                    else
                        0
                    end
                    do
                        arr @ m @ 1 - 8 * + @ arr @ m @ 8 * + @
                        arr @ m @ 1 - 8 * + swap ! arr @ m @ 8 * + swap !
                        m m @ 1 - !
                    end
                end
                j j @ 1 + !
            end
        end
        # (one of each name)
        0 0
        with i k in
            while i @ n @ < do
                k @ 0 == if
                    1
                else
                    arr @ k @ 1 - 8 * + @ dup @ swap 8 + @ arr @ i @ 8 * + @ dup @ swap 8 + @ s= not
                end
                if
                    arr @ k @ 8 * + arr @ i @ 8 * + @ !
                    k k @ 1 + !
                end
                i i @ 1 + !
            end
            arr @ k @
        end
    end
end

# -- arr n: those of them with code
word coded-live
    live-entries
    0
    with arr n k in
        n @ for
            arr @ n @ r@ - 8 * + @
            with e in
                e @ 88 + @ 0 >= if
                    arr @ k @ 8 * + e @ !
                    k k @ 1 + !
                end
            end
        end
        arr @ k @
    end
end

# --: l2_word_table: the count, then (name, its length, its code) by name
word put-word-table
    coded-live
    with arr n in
        "global l2_word_table" say
        "align 8" say
        "l2_word_table:" say
        "    dq " type n @ put-dec nl
        n @ for
            n @ r@ -
            with i in
                "    dq l2_wtab_name_" type i @ put-dec ", " type arr @ i @ 8 * + @ 8 + @ put-dec
                ", " type arr @ i @ 8 * + @ label-text type nl
            end
        end
        n @ for
            n @ r@ -
            with i in
                "l2_wtab_name_" type i @ put-dec ": " type
                arr @ i @ 8 * + @ dup @ swap 8 + @ put-db-bytes0
            end
        end
    end
end

# addr n --: "db" the bytes and 0
word put-db-bytes0
    "db " type
    with a n in
        n @ for
            a @ n @ + r@ - c@ put-dec ", " type
        end
    end
    "0" say
end

# --: --source-embed: the input's text (l2_source_embed) and the catalog of
# the definitions' sources (l2_source_catalog)
word put-source-embed
    "section .data" say
    "global l2_source_embed" say
    "global l2_source_embed_len" say
    "align 8" say
    "l2_source_embed:" say
    0 files entry
    dup 40 + @ swap 32 + @ over -
    with a n in
        0
        with i in
            while i @ n @ <= do
                "    db " type
                i @
                with k in
                    while k @ i @ 16 + < k @ n @ <= and do
                        k @ i @ > if ", " type end
                        "0x" type
                        k @ n @ < if a @ k @ + c@ else 0 end
                        dup 4 shr hex-digit emit 15 band hex-digit emit
                        k k @ 1 + !
                    end
                end
                nl
                i i @ 16 + !
            end
        end
        "align 8" say
        "l2_source_embed_len:" say
        "    dq " type n @ put-dec nl
    end
    live-entries
    with arr n in
        n @ 8 * ct-alloc 0
        with srcs k in
            n @ for
                arr @ n @ r@ - 8 * + @
                dup def-source
                dup if
                    srcs @ k @ 8 * + swap !
                    arr @ k @ 8 * + swap !
                    k k @ 1 + !
                else
                    drop drop
                end
            end
            "global l2_source_catalog" say
            "align 8" say
            "l2_source_catalog:" say
            "    dq " type k @ put-dec nl
            k @ for
                k @ r@ -
                with i in
                    "    dq l2_srccat_name_" type i @ put-dec ", " type arr @ i @ 8 * + @ 8 + @ put-dec
                    ", l2_srccat_src_" type i @ put-dec ", " type srcs @ i @ 8 * + @ @ put-dec nl
                end
            end
            k @ for
                k @ r@ -
                with i in
                    "l2_srccat_name_" type i @ put-dec ":" say
                    arr @ i @ 8 * + @ dup @ swap 8 + @ put-db32
                    "l2_srccat_src_" type i @ put-dec ":" say
                    srcs @ i @ 8 * + @ str-text put-db32
                end
            end
        end
    end
end

# addr n --: the bytes and 0, 32 to a "db" line
word put-db32
    with a n in
        0
        with i in
            while i @ n @ <= do
                "    db " type
                i @
                with k in
                    while k @ i @ 32 + < k @ n @ <= and do
                        k @ i @ > if ", " type end
                        k @ n @ < if a @ k @ + c@ else 0 end put-dec
                        k k @ 1 + !
                    end
                end
                nl
                i i @ 32 + !
            end
        end
    end
end

# ---- Libraries (--artifact other than exe, --c-abi) ----------------------

# addr n --: --artifact's kind (a library unless exe)
word set-artifact
    with a n in
        a @ n @ "exe" s= if
            opt-lib 0 ! art-kind 0 ! ret
        end
        a @ n @ "shared" s= if
            opt-lib 1 ! art-kind 1 ! ret
        end
        a @ n @ "static" s= if
            opt-lib 1 ! art-kind 2 ! ret
        end
        a @ n @ "obj" s= a @ n @ "module" s= or if
            opt-lib 1 ! art-kind 3 ! ret
        end
        "--artifact must be exe, shared, static, obj or module" die
    end
end

# addr n -- addr' n': the name as C takes it (a character it does not take
# as _, and _ before a leading digit), in the pool
word c-abi-name
    pool-free @
    with a n start in
        n @ 0 > if a @ c@ dup '0' >= swap '9' <= and else 0 end if
            '_' pool-byte
        end
        n @ for
            a @ n @ + r@ - c@
            dup c-ident-char? not if
                drop '_'
            end
            pool-byte
        end
        start @ pool-free @ start @ -
    end
end

# c -- flag
word c-ident-char?
    dup 'a' >= over 'z' <= and
    over 'A' >= 2 pick 'Z' <= and or
    over '0' >= 2 pick '9' <= and or
    swap '_' == or
end

# -- arr n: the words a library exports, in the order of their code: the
# definitions in force with code (an inline one only if preserved), not
# immediate
word exported-entries
    coded-entries
    0
    with arr n0 n in
        n0 @ for
            arr @ n0 @ r@ - 8 * + @
            with e in
                e @ 80 + @
                e @ 112 + @ 1 band not and
                e @ 32 + @ 2 != e @ 112 + @ 128 band not and e @ 112 + @ 512 band or and
                e @ 32 + @ 6 != and
                if
                    arr @ n @ 8 * + e @ !
                    n n @ 1 + !
                end
            end
        end
        arr @ n @
    end
end

# addr n --: the bytes as two hex digits each
word put-hex-bytes
    with a n in
        n @ for
            a @ n @ + r@ - c@
            dup 4 shr hex-digit emit 15 band hex-digit emit
        end
    end
end

# --: l2c's SysV wrapper of each exported word, l2_NAME(argc, ...), and
# their C declarations (for the header)
word put-sysv-wrappers
    exported-entries
    with arr n in
        n @ 0 == if
            ret
        end
        # (each name as C takes it)
        n @ 16 * ct-alloc
        with base in
            n @ for
                n @ r@ -
                with i in
                    arr @ i @ 8 * + @ dup @ swap 8 + @ c-abi-name
                    base @ i @ 16 * + 8 + swap ! base @ i @ 16 * + swap !
                end
            end
            n @ 16 * ct-alloc 0 hdr-n 0 !
            with names nn in
                "" say
                "; -----------------------------------------------------------------------------" say
                "; SysV C ABI Wrappers" say
                "; -----------------------------------------------------------------------------" say
                0
                with i in
                    while i @ n @ < do
                        base @ i @ 16 * + dup @ swap 8 + @
                        0
                        with ba bn same in
                            n @ for
                                base @ n @ r@ - 16 * + dup @ swap 8 + @ ba @ bn @ s= if
                                    same same @ 1 + !
                                end
                            end
                            same @ 1 > if
                                # (the name with its word's bytes in hex)
                                pool-free @
                                ba @ bn @ pool-append "__" pool-str
                                arr @ i @ 8 * + @ dup @ swap 8 + @
                                with wa wn in
                                    wn @ for
                                        wa @ wn @ + r@ - c@
                                        dup 4 shr hex-digit pool-byte 15 band hex-digit pool-byte
                                    end
                                end
                                pool-free @ over -
                                with ca cn in
                                    while
                                        ca @ cn @ names @ nn @ name-in?
                                        ca @ cn @ base @ n @ name-in? or
                                    do
                                        '_' pool-byte cn cn @ 1 + !
                                    end
                                    ca @ cn @
                                end
                            else
                                ba @ bn @ names @ nn @ name-in? if
                                    "a SysV wrapper's name collides with another's" die
                                end
                                ba @ bn @
                            end
                        end
                        with ca cn in
                            names @ nn @ 16 * + ca @ ! names @ nn @ 16 * + 8 + cn @ !
                            nn nn @ 1 + !
                            arr @ i @ 8 * + @ ca @ cn @ put-sysv-wrapper
                        end
                        i i @ 1 + !
                    end
                end
                hdr-names names @ !
                hdr-n nn @ !
            end
        end
    end
end

# addr n arr k -- flag: the name is one of the k (address, length) pairs
word name-in?
    with a n arr k in
        k @ for
            arr @ k @ r@ - 16 * + dup @ swap 8 + @ a @ n @ s= if
                1 ret
            end
        end
        0
    end
end

# entry addr n --: l2_NAME: the arguments pushed, the word called, its top
# returned
word put-sysv-wrapper
    with e ca cn in
        "global l2_" type ca @ cn @ type nl
        "l2_" type ca @ cn @ type ":" say
        "    push rbp" say
        "    mov rbp, rsp" say
        "    push rbx" say
        "    push r12" say
        "    push r13" say
        "    sub rsp, 56" say
        "    mov [rbp - 80], rdi" say
        "    mov [rbp - 72], rsi" say
        "    mov [rbp - 64], rdx" say
        "    mov [rbp - 56], rcx" say
        "    mov [rbp - 48], r8" say
        "    mov [rbp - 40], r9" say
        "    lea r12, [rel dstack_top]" say
        "    lea r13, [rel rstack_top]" say
        "    xor ecx, ecx" say
        ".l2_" type ca @ cn @ type "_args_loop:" say
        "    cmp rcx, [rbp - 80]" say
        "    jae .l2_" type ca @ cn @ type "_args_done" say
        "    cmp rcx, 5" say
        "    jae .l2_" type ca @ cn @ type "_stack_arg" say
        "    mov rax, [rbp + rcx * 8 - 72]" say
        "    jmp .l2_" type ca @ cn @ type "_push_arg" say
        ".l2_" type ca @ cn @ type "_stack_arg:" say
        "    mov rax, [rbp + rcx * 8 - 24]" say
        ".l2_" type ca @ cn @ type "_push_arg:" say
        "    sub r12, 8" say
        "    mov [r12], rax" say
        "    inc rcx" say
        "    jmp .l2_" type ca @ cn @ type "_args_loop" say
        ".l2_" type ca @ cn @ type "_args_done:" say
        "    call " type e @ label-text type nl
        "    mov rax, [r12]" say
        "    add r12, 8" say
        "    add rsp, 56" say
        "    pop r13" say
        "    pop r12" say
        "    pop rbx" say
        "    pop rbp" say
        "    ret" say
        "" say
    end
end

# --: the C header of the wrappers, next to the output (its suffix .h)
word write-c-header
    out-path @ dup strlen
    with pa pn in
        pn @
        with k in
            # (the suffix after the last / goes)
            pn @
            with j in
                while j @ 0 > if pa @ j @ 1 - + c@ '/' != else 0 end do
                    j @ 1 - pa @ + c@ '.' == if
                        k j @ 1 - !
                        j 0 !
                    else
                        j j @ 1 - !
                    end
                end
            end
            pool-free @
            pa @ k @ pool-append ".h" pool-str 0 pool-byte
            with hp in
                on @
                with mark in
                    "/* Auto-generated by L2 compiler with --c-abi. Do not edit. */" say
                    "#ifndef L2_WRAPPERS_" type put-guard "_H" say
                    "#define L2_WRAPPERS_" type put-guard "_H" say
                    "" say
                    "#include <stdint.h>" say
                    "" say
                    "#include <stddef.h>" say
                    "" say
                    "#ifdef __cplusplus" say
                    "extern \"C\" {" say
                    "#endif" say
                    "" say
                    hdr-n @ for
                        hdr-names @ hdr-n @ r@ - 16 * +
                        "int64_t l2_" type dup @ swap 8 + @ type "(size_t argc, ...);" say
                    end
                    "" say
                    "#ifdef __cplusplus" say
                    "}" say
                    "#endif" say
                    "" say
                    "#endif /* L2_WRAPPERS_" type put-guard "_H */" say
                    hp @ 0x241 420 sys-open
                    dup 0 < if
                        "cannot write the C header" die
                    end
                    dup obuf @ mark @ + on @ mark @ - write-all
                    sys-close drop
                    on mark @ !
                end
            end
        end
    end
end

# --: the input's stem, as C takes it, in capitals
word put-guard
    0 files entry dup @ swap 8 + @
    with a n in
        n @
        with j in
            while j @ 0 > if a @ j @ 1 - + c@ '/' != else 0 end do
                j j @ 1 - !
            end
            a @ j @ + n @ j @ -
        end
    end
    with a n in
        n @
        with k in
            n @
            with j in
                while j @ 0 > do
                    a @ j @ 1 - + c@ '.' == if
                        k j @ 1 - ! j 0 !
                    else
                        j j @ 1 - !
                    end
                end
            end
            # (".x" keeps its dot: the stem is the whole name)
            k @ 0 == if n @ k ! end
            a @ k @ c-abi-name
        end
    end
    with a n in
        n @ for
            a @ n @ + r@ - c@
            dup 'a' >= over 'z' <= and if 32 - end
            emit
        end
    end
end

# --: the program assembled and linked, as 1 asm-tmp (for --ct-run-main
# and --leak-check)
word build-program
    0 asm-tmp drop 0x241 0x180 sys-open
    dup 0 < if
        "cannot write the program to run" die
    end
    dup code on @ write-all
    sys-close drop
    ct-tb-n @
    with s in
        "nasm -f elf64 -o '" tb-append 1 asm-tmp tb-append ".o' '" tb-append 0 asm-tmp tb-append
        "' && ld -o '" tb-append 1 asm-tmp tb-append "' '" tb-append 1 asm-tmp tb-append
        ".o' -dynamic-linker /lib64/ld-linux-x86-64.so.2 -lc -lm >&2; s=$?; rm -f '" tb-append
        1 asm-tmp tb-append ".o' '" tb-append 0 asm-tmp tb-append "'; exit $s" tb-append
        ct-tb s @ + ct-tb-n @ s @ - sh-run
        ct-tb-n s @ !
        0 != if
            "the program to run cannot be built (nasm, ld)" die
        end
    end
end

# fd -- status: --ct-run-main: the program assembled, linked and run, its
# output to fd, as l2c runs main (in a process of its own, as the program
# runs); its exit status
# --: the --ct-argv arguments, for the program --ct-run-main runs
word tb-ct-argv
    1
    with i in
        while i @ run-from @ if run-from @ 1 - else argc end < do
            argv i @ 8 * + @ dup strlen
            with a n in
                a @ n @ "--ct-argv" s= i @ 1 + argc < and if
                    i i @ 1 + !
                    argv i @ 8 * + @ dup strlen tb-quoted
                else a @ n @ "--ct-argv=" starts-with? if
                    a @ 10 + n @ 10 - tb-quoted
                end end
            end
            i i @ 1 + !
        end
    end
end

word run-program
    with fd in
        build-program
        ct-tb-n @
        with s in
            "'" tb-append 1 asm-tmp tb-append "'" tb-append
            tb-ct-argv
            " >&" tb-append fd @ tb-dec "; s=$?; rm -f '" tb-append
            1 asm-tmp tb-append "'; exit $s" tb-append
            ct-tb s @ + ct-tb-n @ s @ - sh-run
            ct-tb-n s @ !
            8 shr 255 band
        end
    end
end

# ---- --leak-check: the program run under ptrace, as l2c's lk_run --------
# The system calls the program's own code makes (not its C library's) that
# map memory or open descriptors are followed; at its end, the regions still
# mapped and the descriptors still open (past 2) are reported with the words
# that made them, as l2c reports them.

# n -- addr: n bytes of zeros (ct-alloc's memory is fresh)
word lk-alloc ct-alloc end

# value --: as hex
word tb-hex
    dup 15 > if
        dup 4 shr tb-hex
    end
    15 band hex-digit tb-byte
end

# addr -- n: the 2 and 4 bytes at addr, little-endian
word u16@ dup c@ swap 1 + c@ 8 shl bor end
word u32@ dup u16@ swap 2 + u16@ 16 shl bor end

# addr -- flag: in the program's code (a range of lk-rng: start, end, file
# offset)
word lk-own?
    with a in
        lk-nrng @ for
            lk-rng @ lk-nrng @ r@ - 24 * +
            dup @ a @ <= swap 8 + @ a @ >= and if
                1 ret
            end
        end
        0
    end
end

# --: the executable's code ranges, from its program headers, and its file
# in memory (lk-file)
word lk-load-exe
    1 asm-tmp drop 0 0 sys-open
    dup 0 < if
        "--leak-check: cannot read the program" die
    end
    statbuf
    with fd sb in
        fd @ sb @ sys-fstat drop
        sb @ 48 + @
        with size in
            size @ 8 + lk-alloc lk-file swap !
            fd @ lk-file @ size @ read-full drop
            fd @ sys-close drop
        end
    end
    lk-file @
    with f in
        8 24 * lk-alloc lk-rng swap ! lk-nrng 0 !
        f @ 32 + @ f @ 54 + u16@ f @ 56 + u16@
        with phoff phsize phnum in
            phnum @ for
                f @ phoff @ + phnum @ r@ - phsize @ * +
                with ph in
                    ph @ u32@ 1 == ph @ 4 + u32@ 1 band and lk-nrng @ 8 < and if
                        lk-rng @ lk-nrng @ 24 * +
                        dup ph @ 16 + @ !
                        dup 8 + ph @ 16 + @ ph @ 40 + @ + !
                        16 + ph @ 8 + @ !
                        lk-nrng lk-nrng @ 1 + !
                    end
                end
            end
        end
    end
end

# addr -- addr' flag: the bytes of the program's code at a run-time address,
# in lk-file
word lk-code
    with a in
        lk-nrng @ for
            lk-rng @ lk-nrng @ r@ - 24 * +
            with g in
                g @ @ a @ <= a @ 5 + g @ 8 + @ <= and if
                    lk-file @ g @ 16 + @ + a @ g @ @ - + 1 ret
                end
            end
        end
        0 0
    end
end

# -- site: the call site of the system call stopped at: rip, then the
# values of the 1024 bytes above rsp that are addresses in the program's
# code (an array: its length, then them)
word lk-site
    lk-regs @
    with rg in
        lk-mem @ lk-scan @ 1024 rg @ 152 + @ 4 17 syscall
        dup 0 < if drop 0 end 8 /
        with words in
            words @ 2 + 8 * lk-alloc
            with s in
                s @ 8 + rg @ 128 + @ !
                1
                with k in
                    words @ for
                        lk-scan @ words @ r@ - 8 * + @
                        dup lk-own? if
                            s @ k @ 1 + 8 * + swap !
                            k k @ 1 + !
                        else
                            drop
                        end
                    end
                    s @ k @ !
                end
                s @
            end
        end
    end
end

# ---- The ledger of regions (start, length, site: 24 bytes each)

# start len site --
word lk-add
    lk-nmreg @ 65536 >= if
        "--leak-check: too many regions mapped" die
    end
    lk-mreg @ lk-nmreg @ 24 * +
    with st ln si r in
        r @ st @ ! r @ 8 + ln @ ! r @ 16 + si @ !
    end
    lk-nmreg lk-nmreg @ 1 + !
end

# lo length -- covered site: [lo, lo + length in pages) taken out of the
# regions it overlaps (what is left of each kept); the bytes it covered,
# and the site of the lowest region
word lk-release
    over swap 4095 + 4096 / 4096 * +
    0 -1 0 0 lk-nmreg @
    with lo hi covered first fsite i initial in
        initial @ for
            i @ lk-nmreg @ < if
                lk-mreg @ i @ 24 * +
                dup @ over 8 + @ over + rot 16 + @
                with rs re rsite in
                    rs @ hi @ >= re @ lo @ <= or if
                        i i @ 1 + !
                    else
                        rs @ first @ < first @ -1 == or if
                            first rs @ ! fsite rsite @ !
                        end
                        lk-mreg @ i @ 24 * + dup 24 + swap lk-nmreg @ i @ - 1 - 24 * copy-bytes
                        lk-nmreg lk-nmreg @ 1 - !
                        covered covered @ re @ hi @ min rs @ lo @ max - + !
                        rs @ lo @ < if
                            rs @ lo @ rs @ - rsite @ lk-add
                        end
                        re @ hi @ > if
                            hi @ re @ hi @ - rsite @ lk-add
                        end
                    end
                end
            end
        end
        covered @ fsite @
    end
end

# text-addr text-n site list count-var --: an anomaly (its text, site)
word lk-anomaly
    with ta tn si list cv in
        cv @ @ 4096 < if
            list @ cv @ @ 24 * +
            dup ta @ ! dup 8 + tn @ ! 16 + si @ !
            cv cv @ @ 1 + !
        end
    end
end

# start -- addr n: the text from start on (taken back)
word lk-text
    with s in
        ct-tb s @ + ct-tb-n @ s @ - ct-str str-text
        ct-tb-n s @ !
    end
end

# length result site --
word lk-mmap
    lk-cnt @ dup @ 1 + !
    with ln res si in
        res @ 0 < ln @ 0 <= or if
            ret
        end
        res @ ln @ lk-release drop drop
        res @ ln @ si @ lk-add
    end
end

# addr length result site --
word lk-munmap
    lk-cnt @ 8 + dup @ 1 + !
    with ad ln res si in
        res @ 0 != ln @ 0 <= or if
            ret
        end
        ad @ ln @ lk-release drop 0 == if
            ct-tb-n @
            with s in
                "munmap of 0x" tb-append ad @ tb-hex " (" tb-append ln @ tb-dec
                " bytes), which the program did not map" tb-append
                s @ lk-text si @ lk-man @ lk-nman lk-anomaly
            end
        end
    end
end

# old len new-len result site --
word lk-mremap
    lk-cnt @ 16 + dup @ 1 + !
    with old oln nln res si in
        res @ 0 < if
            ret
        end
        oln @ 0 <= nln @ 0 <= or if
            ct-tb-n @
            with s in
                "mremap of 0x" tb-append old @ tb-hex " from " tb-append oln @ tb-dec " to " tb-append
                nln @ tb-dec " bytes" tb-append
                s @ lk-text si @ lk-man @ lk-nman lk-anomaly
            end
            ret
        end
        old @ oln @ lk-release
        with covered at in
            covered @ oln @ < if
                ct-tb-n @
                with s in
                    "mremap of 0x" tb-append old @ tb-hex " (" tb-append oln @ tb-dec " bytes), which the program " tb-append
                    covered @ 0 == if "did not map" else "mapped only in part" end tb-append
                    s @ lk-text si @ lk-man @ lk-nman lk-anomaly
                end
            end
            res @ nln @ lk-release drop drop
            res @ nln @ at @ if at @ else si @ end lk-add
        end
    end
end

# ---- The ledger of descriptors (fd, how as addr and length, site: 32
# bytes each), and those the program was started with (lk-inh)

# fd --
word lk-inh-drop
    0
    with fd k in
        lk-ninh @ for
            lk-inh @ lk-ninh @ r@ - 8 * + @
            dup fd @ != if
                lk-inh @ k @ 8 * + swap !
                k k @ 1 + !
            else
                drop
            end
        end
        lk-ninh k @ !
    end
end

# fd -- index: in lk-fds (-1: not there)
word lk-fd-index
    with fd in
        lk-nfds @ for
            lk-nfds @ r@ -
            dup 32 * lk-fds @ + @ fd @ == if
                ret
            end
            drop
        end
        -1
    end
end

# index --
word lk-fd-remove
    with i in
        lk-fds @ i @ 32 * + dup 32 + swap lk-nfds @ i @ - 1 - 32 * copy-bytes
        lk-nfds lk-nfds @ 1 - !
    end
end

# fd how-addr how-n site --
word lk-fd-open
    with fd ha hn si in
        fd @ 0 < if
            ret
        end
        lk-cnt @ 24 + dup @ 1 + !
        fd @ lk-inh-drop
        fd @ lk-fd-index
        dup 0 >= if lk-fd-remove else drop end
        lk-nfds @ 16384 < if
            lk-fds @ lk-nfds @ 32 * +
            dup fd @ ! dup 8 + ha @ ! dup 16 + hn @ ! 24 + si @ !
            lk-nfds lk-nfds @ 1 + !
        end
    end
end

# fd how-addr how-n site --
word lk-fd-replace
    with fd ha hn si in
        fd @ 0 < if
            ret
        end
        fd @ lk-fd-index
        dup 0 >= if
            lk-cnt @ 32 + dup @ 1 + !
            lk-fd-remove
        else
            drop
        end
        fd @ ha @ hn @ si @ lk-fd-open
    end
end

# fd result site --
word lk-fd-close
    with fd res si in
        res @ -9 == if
            ct-tb-n @
            with s in
                "close of fd " tb-append fd @ tb-dec ", which is not open (closed twice?)" tb-append
                s @ lk-text si @ lk-fan @ lk-nfan lk-anomaly
            end
            ret
        end
        fd @ lk-fd-index
        dup 0 >= if
            lk-cnt @ 32 + dup @ 1 + !
            lk-fd-remove
        else
            drop fd @ lk-inh-drop
        end
    end
end

# first last result --
word lk-fd-close-range
    with first last res in
        res @ 0 != if
            ret
        end
        0
        with i in
            while i @ lk-nfds @ < do
                lk-fds @ i @ 32 * + @
                dup first @ >= swap last @ <= and if
                    lk-cnt @ 32 + dup @ 1 + !
                    i @ lk-fd-remove
                else
                    i i @ 1 + !
                end
            end
        end
        0
        with k in
            lk-ninh @ for
                lk-inh @ lk-ninh @ r@ - 8 * + @
                dup first @ >= over last @ <= and not if
                    lk-inh @ k @ 8 * + swap !
                    k k @ 1 + !
                else
                    drop
                end
            end
            lk-ninh k @ !
        end
    end
end

# nr -- addr n: the name of a call that opens a descriptor (0 0: none)
word lk-opener
    match
        [2] => "open" [257] => "openat" [437] => "openat2" [85] => "creat" [41] => "socket"
        [43] => "accept" [288] => "accept4" [32] => "dup" [213] => "epoll_create"
        [291] => "epoll_create1" [284] => "eventfd" [290] => "eventfd2" [283] => "timerfd_create"
        [282] => "signalfd" [289] => "signalfd4" [253] => "inotify_init" [294] => "inotify_init1"
        [319] => "memfd_create" [300] => "fanotify_init" [323] => "userfaultfd"
        [298] => "perf_event_open" [434] => "pidfd_open" [424] => "pidfd_getfd"
        [_] => 0 0
    end
end

# nr -- flag
word lk-traced?
    dup 9 == over 11 == or over 25 == or over 3 == or over 33 == or over 292 == or over 72 == or
    over 436 == or over 22 == or over 293 == or over 53 == or
    swap lk-opener drop 0 != or
end

# nr a0 a1 a2 a3 result site --: a call made, in the ledgers
word lk-record
    with nr a0 a1 a2 a3 res si in
        nr @ 9 == if a1 @ res @ si @ lk-mmap ret end
        nr @ 11 == if a0 @ a1 @ res @ si @ lk-munmap ret end
        nr @ 25 == if a0 @ a1 @ a2 @ res @ si @ lk-mremap ret end
        nr @ 3 == if a0 @ 0xffffffff band res @ si @ lk-fd-close ret end
        nr @ 33 == if res @ "dup2" si @ lk-fd-replace ret end
        nr @ 292 == if res @ "dup3" si @ lk-fd-replace ret end
        nr @ 72 == if
            a1 @ 0 == a1 @ 1030 == or if
                res @ "fcntl F_DUPFD" si @ lk-fd-open
            end
            ret
        end
        nr @ 436 == if a0 @ a1 @ res @ lk-fd-close-range ret end
        nr @ 22 == nr @ 293 == or nr @ 53 == or if
            res @ 0 == lk-mem @ 0 >= and if
                nr @ 53 == if a3 @ else a0 @ end
                with at in
                    lk-mem @ lk-scan @ 8 at @ 4 17 syscall 8 == if
                        "socketpair"
                        nr @ 293 == if drop drop "pipe2" end
                        nr @ 22 == if drop drop "pipe" end
                        with ha hn in
                            lk-scan @ u32@ ha @ hn @ si @ lk-fd-open
                            lk-scan @ 4 + u32@ ha @ hn @ si @ lk-fd-open
                        end
                    end
                end
            end
            ret
        end
        nr @ lk-opener
        dup 0 != if
            with ha hn in
                res @ ha @ hn @ si @ lk-fd-open
            end
        else
            drop drop
        end
    end
end

# ---- Naming call sites: the program's functions (from nm), by address

# addr n -- addr' n': a word's name from its label, as l2c's lk_demangle
# (w_, or a renamed definition's R and a letter, taken off; a _ before a
# digit too; _ and two lowercase hex digits of a byte not a letter, digit or
# _ undone); another label as it is
word lk-demangle
    with a n in
        n @ 2 > if a @ 2 "w_" s= else 0 end
        n @ 2 > if a @ c@ 'R' == a @ 1 + c@ alpha? and else 0 end or
        not if
            a @ n @ ret
        end
        pool-free @ 2
        with start i in
            i @ 1 + n @ < if a @ i @ + c@ '_' == a @ i @ 1 + + c@ dup '0' >= swap '9' <= and and else 0 end if
                i i @ 1 + !
            end
            while i @ n @ < do
                i @ 2 + n @ < if
                    a @ i @ + c@ '_' == a @ i @ 1 + + c@ lower-hex? and a @ i @ 2 + + c@ lower-hex? and
                else
                    0
                end
                if
                    a @ i @ 1 + + c@ hex-value 4 shl a @ i @ 2 + + c@ hex-value bor
                    dup alnum? over '_' == or if
                        drop a @ i @ + c@ pool-byte i i @ 1 + !
                    else
                        pool-byte i i @ 3 + !
                    end
                else
                    a @ i @ + c@ pool-byte i i @ 1 + !
                end
            end
            start @ pool-free @ start @ -
        end
    end
end

# c -- flag: 0-9 or a-f
word lower-hex?
    dup '0' >= over '9' <= and swap dup 'a' >= swap 'f' <= and or
end

# c -- flag
word alpha?
    dup 'a' >= over 'z' <= and swap dup 'A' >= swap 'Z' <= and or
end

# c -- value: a hex digit's
word hex-value
    dup '9' <= if
        '0' - ret
    end
    dup 'a' >= if
        'a' - 10 + ret
    end
    'A' - 10 +
end

# --: lk-fn: the program's functions, ascending (address, name address,
# name length)
word lk-load-names
    lk-fnn 0 !
    ct-tb-n @
    with s in
        "nm -n --defined-only '" tb-append 1 asm-tmp tb-append "' > '" tb-append 0 asm-tmp tb-append
        "' 2>/dev/null" tb-append
        ct-tb s @ + ct-tb-n @ s @ - sh-run drop
        ct-tb-n s @ !
    end
    0 asm-tmp drop 0 0 sys-open
    dup 0 < if
        drop ret
    end
    statbuf
    with fd sb in
        fd @ sb @ sys-fstat drop
        sb @ 48 + @
        with size in
            size @ 8 + lk-alloc
            with text in
                fd @ text @ size @ read-full drop
                fd @ sys-close drop
                0 asm-tmp drop 1 87 syscall drop
                size @ 64 / 2 + 24 * lk-alloc lk-fn swap !
                text @ dup size @ +
                with p e in
                    while p @ e @ < do
                        p @ e @ line-end
                        with q in
                            p @ q @ p @ - lk-nm-line
                            p q @ 1 + !
                        end
                    end
                end
            end
        end
    end
end

# addr n --: an nm line, "address type label": a function kept (t or T, not
# a local label of nasm's, one of l2s's branch labels or a callback's entry)
word lk-nm-line
    with a n in
        0 0
        with v i in
            while i @ n @ < if a @ i @ + c@ 32 != else 0 end do
                v v @ 4 shl a @ i @ + c@ hex-value bor !
                i i @ 1 + !
            end
            i i @ 1 + !
            i @ n @ >= if
                ret
            end
            a @ i @ + c@
            with ty in
                ty @ 't' != ty @ 'T' != and if
                    ret
                end
            end
            i i @ 2 + !
            i @ n @ >= if
                ret
            end
            a @ i @ + n @ i @ -
            with la ln in
                ln @ for
                    la @ ln @ + r@ - c@ '.' == if
                        ret
                    end
                end
                la @ c@ 'L' == if
                    ret
                end
                ln @ 5 >= if la @ 5 "l2cb_" s= else 0 end if
                    ret
                end
                lk-fn @ lk-fnn @ 24 * +
                dup v @ !
                8 + la @ ln @ lk-demangle
                with na nn in
                    dup na @ ! 8 + nn @ !
                end
                lk-fnn lk-fnn @ 1 + !
            end
        end
    end
end

# addr -- index: the function at addr (-1: before the first)
word lk-function
    0 lk-fnn @
    with a lo hi in
        while lo @ hi @ < do
            lo @ hi @ + 2 /
            dup 24 * lk-fn @ + @ a @ <= if
                1 + lo swap !
            else
                hi swap !
            end
        end
        lo @ 1 -
    end
end

# index -- addr n
word lk-fname 24 * lk-fn @ + 8 + dup @ swap 8 + @ end

# site -- addr n: "word <- caller <- ..." ("" when unknown)
word lk-resolve
    with si in
        si @ 0 == if "" ret end
        si @ @ 0 == if "" ret end
        lk-fnn @ -1 == if
            lk-load-names
        end
        lk-fnn @ 0 == if "" ret end
        si @ 8 + @ lk-function
        dup 0 < if
            drop "" ret
        end
        6 8 * lk-alloc 1
        with cur frames n in
            frames @ cur @ !
            1 1
            with i go in
                while go @ if i @ si @ @ < else 0 end do
                    n @ 6 >= if go 0 ! end
                    go @ if
                        frames @ n @ 1 - 8 * + @ lk-fname
                        over over "main" s= rot rot "_start" s= or if go 0 ! end
                    end
                    go @ if
                        si @ i @ 1 + 8 * + @
                        with rt in
                            rt @ 5 - lk-code
                            if
                                dup c@ 0xe8 == if
                                    1 + u32@ dup 0x80000000 band if 0x100000000 - end rt @ +
                                    lk-function frames @ n @ 1 - 8 * + @ == if
                                        rt @ 1 - lk-function
                                        dup 0 < if
                                            drop go 0 !
                                        else
                                            frames @ n @ 8 * + swap !
                                            n n @ 1 + !
                                        end
                                    end
                                else
                                    drop
                                end
                            else
                                drop
                            end
                        end
                    end
                    i i @ 1 + !
                end
            end
            ct-tb-n @ 1
            with s first in
                n @ for
                    frames @ n @ r@ - 8 * + @ lk-fname
                    over over "_start" s= if
                        drop drop
                    else
                        first @ not if " <- " tb-append end
                        tb-append
                        first 0 !
                    end
                end
                s @ lk-text
            end
        end
    end
end

# ---- The report: lines grouped by (kind, call site), the biggest groups
# first (group: kind addr, n, site addr, n, count, sum, first addr, first
# size, fds list address, its count: 80 bytes)

# kind-a kind-n site-a site-n -- group
word lk-group
    with ka kn sa sn in
        lk-ngrp @ for
            lk-grp @ lk-ngrp @ r@ - 80 * +
            with g in
                g @ @ g @ 8 + @ ka @ kn @ s= g @ 16 + @ g @ 24 + @ sa @ sn @ s= and if
                    g @ ret
                end
            end
        end
        lk-grp @ lk-ngrp @ 80 * +
        dup ka @ ! dup 8 + kn @ ! dup 16 + sa @ ! dup 24 + sn @ !
        dup 64 + 4096 8 * lk-alloc !
        lk-ngrp lk-ngrp @ 1 + !
    end
end

# addr n fd --: the text written to fd
word lk-write
    rot rot write-all
end

# fd --: the groups' lines (fds: as descriptors), the 12 biggest
word lk-print-details
    with fd in
        # (stable, by count, biggest first)
        1
        with i in
            while i @ lk-ngrp @ < do
                i @
                with j in
                    while j @ 0 > if lk-grp @ j @ 1 - 80 * + 32 + @ lk-grp @ j @ 80 * + 32 + @ < else 0 end do
                        lk-grp @ j @ 1 - 80 * + lk-scan @ 80 copy-bytes
                        lk-grp @ j @ 80 * + lk-grp @ j @ 1 - 80 * + 80 copy-bytes
                        lk-scan @ lk-grp @ j @ 80 * + 80 copy-bytes
                        j j @ 1 - !
                    end
                end
                i i @ 1 + !
            end
        end
        lk-ngrp @ 12 min for
            lk-ngrp @ 12 min r@ - 80 * lk-grp @ +
            ct-tb-n @
            with g s in
                g @ dup @ swap 8 + @
                with ka kn in
                    kn @ 8 >= if ka @ 8 "anomaly:" s= else 0 end if
                        "[ctvm]   " tb-append ka @ 8 + kn @ 8 - tb-append
                        g @ 32 + @ 1 > if " (x" tb-append g @ 32 + @ tb-dec ")" tb-append end
                        g @ 24 + @ if ", in " tb-append g @ 16 + @ g @ 24 + @ tb-append end
                    else
                        lk-fdmode @ not if
                            g @ 32 + @ 1 == if
                                "[ctvm]   " tb-append g @ 56 + @ tb-dec " bytes at 0x" tb-append g @ 48 + @ tb-hex
                                " still mapped" tb-append
                            else
                                "[ctvm]   " tb-append g @ 32 + @ tb-dec " regions, " tb-append g @ 40 + @ tb-dec
                                " bytes still mapped" tb-append
                            end
                            g @ 24 + @ if ", mapped in " tb-append g @ 16 + @ g @ 24 + @ tb-append end
                        else
                            g @ 32 + @ 1 == if
                                "[ctvm]   fd " tb-append g @ lk-fd-list " (" tb-append ka @ kn @ tb-append
                                ") still open" tb-append
                            else
                                "[ctvm]   " tb-append g @ 32 + @ tb-dec " fds (" tb-append ka @ kn @ tb-append
                                ": " tb-append g @ lk-fd-list ") still open" tb-append
                            end
                            g @ 24 + @ if ", opened in " tb-append g @ 16 + @ g @ 24 + @ tb-append end
                        end
                    end
                end
                "\n" tb-append
                s @ lk-text fd @ lk-write
            end
        end
        lk-ngrp @ 12 > if
            ct-tb-n @
            with s in
                "[ctvm]   ... and " tb-append lk-ngrp @ 12 - tb-dec " more call sites\n" tb-append
                s @ lk-text fd @ lk-write
            end
        end
    end
end

# group --: its descriptors, 8 at most, ", " between
word lk-fd-list
    with g in
        g @ 72 + @ 8 min for
            g @ 72 + @ 8 min r@ -
            dup 0 > if ", " tb-append end
            8 * g @ 64 + @ + @ tb-dec
        end
        g @ 72 + @ 8 > if ", ..." tb-append end
    end
end

# -- flag: the regions still mapped and the anomalies, reported (to stderr
# when there are, else to stdout)
word lk-report-maps
    0
    with bytes in
        lk-nmreg @ for
            bytes bytes @ lk-mreg @ lk-nmreg @ r@ - 24 * + 8 + @ + !
        end
        lk-nmreg @ 0 > lk-nman @ 0 > or
        with issues in
            issues @ if 2 else out-fd @ end
            ct-tb-n @
            with fd s in
                "[ctvm] mmap leak check " tb-append issues @ if "failed" else "passed" end tb-append
                ": leaked_regions=" tb-append lk-nmreg @ tb-dec " leaked_bytes=" tb-append bytes @ tb-dec
                " mmap_calls=" tb-append lk-cnt @ @ tb-dec " munmap_calls=" tb-append lk-cnt @ 8 + @ tb-dec
                " mremap_calls=" tb-append lk-cnt @ 16 + @ tb-dec " anomalies=" tb-append lk-nman @ tb-dec
                "\n" tb-append
                s @ lk-text fd @ lk-write
                issues @ if
                    lk-ngrp 0 ! lk-fdmode 0 !
                    lk-nmreg @ for
                        lk-mreg @ lk-nmreg @ r@ - 24 * +
                        with r in
                            "leak" r @ 16 + @ lk-resolve lk-group
                            with g in
                                g @ 32 + @ 0 == if
                                    g @ 48 + r @ @ ! g @ 56 + r @ 8 + @ !
                                end
                                g @ 32 + dup @ 1 + !
                                g @ 40 + dup @ r @ 8 + @ + !
                            end
                        end
                    end
                    lk-nman @ lk-man @ lk-group-anomalies
                    fd @ lk-print-details
                end
            end
            issues @
        end
    end
end

# count list --: anomalies into groups, as "anomaly:" and their text
word lk-group-anomalies
    with cnt list in
        cnt @ for
            list @ cnt @ r@ - 24 * +
            ct-tb-n @
            with an s in
                "anomaly:" tb-append an @ @ an @ 8 + @ tb-append
                s @ lk-text an @ 16 + @ lk-resolve lk-group
                32 + dup @ 1 + !
            end
        end
    end
end

# -- flag: the descriptors still open (past 2) and the anomalies, reported
word lk-report-fds
    0
    with leaked in
        lk-nfds @ for
            lk-fds @ lk-nfds @ r@ - 32 * + @ 2 > if leaked leaked @ 1 + ! end
        end
        leaked @ 0 > lk-nfan @ 0 > or
        with issues in
            issues @ if 2 else out-fd @ end
            ct-tb-n @
            with fd s in
                "[ctvm] fd leak check " tb-append issues @ if "failed" else "passed" end tb-append
                ": leaked_fds=" tb-append leaked @ tb-dec " opened=" tb-append lk-cnt @ 24 + @ tb-dec
                " closed=" tb-append lk-cnt @ 32 + @ tb-dec " anomalies=" tb-append lk-nfan @ tb-dec
                "\n" tb-append
                s @ lk-text fd @ lk-write
                issues @ if
                    # (by descriptor number)
                    1
                    with i in
                        while i @ lk-nfds @ < do
                            i @
                            with j in
                                while j @ 0 > if lk-fds @ j @ 1 - 32 * + @ lk-fds @ j @ 32 * + @ > else 0 end do
                                    lk-fds @ j @ 1 - 32 * + lk-scan @ 32 copy-bytes
                                    lk-fds @ j @ 32 * + lk-fds @ j @ 1 - 32 * + 32 copy-bytes
                                    lk-scan @ lk-fds @ j @ 32 * + 32 copy-bytes
                                    j j @ 1 - !
                                end
                            end
                            i i @ 1 + !
                        end
                    end
                    lk-ngrp 0 ! lk-fdmode 1 !
                    lk-nfds @ for
                        lk-fds @ lk-nfds @ r@ - 32 * +
                        with f in
                            f @ @ 2 > if
                                f @ 8 + @ f @ 16 + @ f @ 24 + @ lk-resolve lk-group
                                with g in
                                    g @ 32 + dup @ 1 + !
                                    g @ 72 + @ 4096 < if
                                        g @ 64 + @ g @ 72 + @ 8 * + f @ @ !
                                        g @ 72 + dup @ 1 + !
                                    end
                                end
                            end
                        end
                    end
                    lk-nfan @ lk-fan @ lk-group-anomalies
                    fd @ lk-print-details
                end
            end
            issues @
        end
    end
end

# -- addr: text from start (a string record's text, with a 0 after it)
word lk-cstr lk-text drop end

# pid --: the descriptors the program starts with (lk-inh), from /proc
word lk-inherited
    ct-tb-n @
    with pid s in
        "/proc/" tb-append pid @ tb-dec "/fd" tb-append
        s @ lk-cstr 0x10000 0 sys-open
    end
    dup 0 < if
        drop ret
    end
    4096 lk-alloc
    with fd buf in
        begin
            fd @ buf @ 4096 3 217 syscall
            dup 0 <= if
                drop fd @ sys-close drop ret
            end
            0
            with got at in
                while at @ got @ < do
                    buf @ at @ + 19 +
                    with nm in
                        nm @ c@ dup '0' >= swap '9' <= and lk-ninh @ 1024 < and if
                            0
                            with v in
                                while nm @ c@ dup '0' >= swap '9' <= and do
                                    v v @ 10 * nm @ c@ '0' - + !
                                    nm nm @ 1 + !
                                end
                                lk-inh @ lk-ninh @ 8 * + v @ !
                                lk-ninh lk-ninh @ 1 + !
                            end
                        end
                    end
                    at at @ buf @ at @ + 16 + u16@ + !
                end
            end
        again
    end
end

# -- status: --leak-check: the program built and run traced (its own code's
# calls that map memory or open descriptors in the ledgers), then the
# report; the program's exit status, or 1 when something is reported
word lk-run
    build-program
    lk-load-exe
    216 lk-alloc lk-regs swap !
    1024 lk-alloc lk-scan swap !
    65536 24 * lk-alloc lk-mreg swap ! lk-nmreg 0 !
    16384 32 * lk-alloc lk-fds swap ! lk-nfds 0 !
    1024 8 * lk-alloc lk-inh swap ! lk-ninh 0 !
    4096 24 * lk-alloc lk-man swap ! lk-nman 0 !
    4096 24 * lk-alloc lk-fan swap ! lk-nfan 0 !
    48 lk-alloc lk-cnt swap !
    4096 80 * lk-alloc lk-grp swap ! lk-ngrp 0 !
    lk-fnn -1 !
    lk-mem -1 !
    # (the program's path, and its argv: the path alone)
    1 asm-tmp
    with pa pn in
        pn @ 1 + lk-alloc
        dup pa @ swap pn @ 1 + copy-bytes
    end
    24 lk-alloc 16 lk-alloc
    with path args st in
        args @ path @ ! args @ 8 + 0 !
        0 57 syscall
        dup 0 == if
            drop
            # (the program's stdout is l2s's)
            out-fd @ 1 != if
                out-fd @ 1 2 33 syscall drop
            end
            0 0 0 0 4 101 syscall drop
            path @ args @ argv argc 1 + 8 * + 3 59 syscall drop
            127 1 60 syscall
        end
        with pid in
            pid @ 0 < if
                "--leak-check: cannot trace the program here" die
            end
            pid @ st @ 0 0 4 61 syscall drop
            st @ @ 0xff band 0x7f != if
                "--leak-check: cannot trace the program here" die
            end
            0x4200 pid @ 0 0x100001 4 101 syscall drop
            pid @ lk-inherited
            ct-tb-n @
            with s in
                "/proc/" tb-append pid @ tb-dec "/mem" tb-append
                s @ lk-cstr 0 0 sys-open lk-mem swap !
            end
            0 0 0 0 0 0 0 0 0 0 1
            with incall pending pnr pa0 pa1 pa2 pa3 psite deliver code go in
                while go @ do
                    24 pid @ 0 deliver @ 4 101 syscall drop
                    deliver 0 !
                    pid @ st @ 0 0 4 61 syscall 0 < if
                        go 0 !
                    else
                        st @ @ 0xffffffff band
                        with sv in
                            sv @ 0x7f band 0 == if
                                code sv @ 8 shr 0xff band ! go 0 !
                            end
                            go @ if sv @ 0x7f band 0x7f != else 0 end if
                                code sv @ 0x7f band 128 + ! go 0 !
                            end
                            go @ if
                                sv @ 8 shr 0xff band
                                with stop in
                                    stop @ 0x85 != if
                                        stop @ 5 != if deliver stop @ ! end
                                    else
                                        12 pid @ 0 lk-regs @ 4 101 syscall drop
                                        lk-regs @
                                        with rg in
                                            incall @ not if
                                                incall 1 !
                                                rg @ 120 + @ lk-traced? rg @ 128 + @ lk-own? and if
                                                    pending 1 !
                                                    pnr rg @ 120 + @ !
                                                    pa0 rg @ 112 + @ ! pa1 rg @ 104 + @ !
                                                    pa2 rg @ 96 + @ ! pa3 rg @ 56 + @ !
                                                    psite lk-site !
                                                end
                                            else
                                                incall 0 !
                                                pending @ if
                                                    pending 0 !
                                                    pnr @ pa0 @ pa1 @ pa2 @ pa3 @ rg @ 80 + @ psite @ lk-record
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                lk-mem @ 0 >= if
                    lk-mem @ sys-close drop
                end
                lk-report-maps lk-report-fds or
                1 asm-tmp drop 1 87 syscall drop
                if 1 else code @ 0xff band end
            end
        end
    end
end

# ---- Events --------------------------------------------------------------
#
# An event is a map {event, timestamp_ns, payload}; a subscription a word
# run with each event whose name its pattern (* ? [...], as fnmatch's)
# matches, given its own copy of the event.

# pa pn sa sn -- flag: the name matches the pattern
word glob?
    with pa pn sa sn in
        pn @ 0 == if
            sn @ 0 == ret
        end
        pa @ c@ '*' == if
            sn @ 1 + for
                pa @ 1 + pn @ 1 - sa @ sn @ + r@ - 1 + r@ 1 - glob? if
                    1 ret
                end
            end
            0 ret
        end
        sn @ 0 == if
            0 ret
        end
        pa @ c@ '[' == if
            # (a set: its characters and ranges, ! or ^ for its complement)
            1 0
            with i neg in
                i @ pn @ < if pa @ i @ + c@ dup '!' == swap '^' == or else 0 end if
                    neg 1 ! i 2 !
                end
                0 i @
                with hit j in
                    while j @ pn @ < if pa @ j @ + c@ ']' != j @ i @ == or else 0 end do
                        j @ 2 + pn @ < if pa @ j @ 1 + + c@ '-' == pa @ j @ 2 + + c@ ']' != and else 0 end if
                            sa @ c@ pa @ j @ + c@ >= sa @ c@ pa @ j @ 2 + + c@ <= and if
                                hit 1 !
                            end
                            j j @ 3 + !
                        else
                            sa @ c@ pa @ j @ + c@ == if
                                hit 1 !
                            end
                            j j @ 1 + !
                        end
                    end
                    j @ pn @ < if
                        hit @ neg @ != if
                            pa @ j @ + 1 + pn @ j @ - 1 - sa @ 1 + sn @ 1 - glob? ret
                        end
                        0 ret
                    end
                end
            end
        end
        pa @ c@ '?' == pa @ c@ sa @ c@ == or if
            pa @ 1 + pn @ 1 - sa @ 1 + sn @ 1 - glob? ret
        end
        0
    end
end

# addr n -- map: an event's map, checked (the word's name in the error)
word cpop-event
    with wa wn in
        cpop
        with k v in
            k @ 8 == if
                v @ "event" map-lookup if
                    drop 1 == if
                        v @ "payload" map-lookup if
                            drop 8 == if
                                v @ ret
                            end
                        else
                            drop drop
                        end
                    end
                else
                    drop drop
                end
            end
            ct-tb-n @
            with s in
                wa @ wn @ tb-append " expects an event map with 'event' and 'payload'" tb-append
                s @ tb-take str-text fail-tok
            end
            0
        end
    end
end

# kind payload flag --: a value and whether it was found (nil when not)
word cpush-int-after
    if
        cpush 1 cpush-int
    else
        drop drop 7 0 cpush 0 cpush-int
    end
end

# -- ns: the time, in nanoseconds
word now-ns
    asm-scr dup 0 swap 2 228 syscall drop
    dup @ 1000000000 * swap 8 + @ +
end

word b-event-new
    cpop
    with k v in
        k @ 1 != if 1 else v @ @ 0 == end if
            "event-new: event name must be a non-empty string" fail-tok
        end
        map-make
        dup "event" 1 v @ map-sput
        dup "payload" 8 map-make map-sput
        8 swap cpush
    end
end

word b-event-payload-get
    cpop map-key-check "event-payload-get" cpop-event
    with kk kp m in
        m @ "payload" map-lookup drop nip
        kk @ kp @ map-find-value cpush-int-after
    end
end

# map kind payload -- kind payload flag
word map-find-value
    with m kk kp in
        m @ kk @ kp @ map-find
        dup 0 < if
            drop 7 0 0 ret
        end
        m @ 8 + @ swap list-at val@ 1
    end
end

word b-event-payload-set
    cpop cpop map-key-check "event-payload-set" cpop-event
    with vk vp kk kp m in
        m @ "payload" map-lookup drop nip kk @ kp @ vk @ vp @ map-put
        8 m @ cpush
    end
end

# -- handle: a subscription's handle ({event-subscription: number})
word sub-handle
    map-make dup "event-subscription" 0 sub-id @ map-sput
end

# pattern handler --: a subscription
word subscribe
    with p h in
        subs nsubs @ 32 * +
        sub-id sub-id @ 1 + !
        dup sub-id @ !
        dup 8 + p @ !
        dup 16 + h @ !
        24 + 0 !
        nsubs nsubs @ 1 + !
    end
end

word b-event-subscribe
    cpop cpop cpop
    with ok ov hk hv pk pv in
        pk @ 1 != if 1 else pv @ @ 0 == end if
            "ct-event-subscribe: pattern must be a non-empty string" fail-tok
        end
        hk @ 1 != if 1 else hv @ @ 0 == end if
            "ct-event-subscribe: handler must be a non-empty word name" fail-tok
        end
        ok @ 7 != if
            "ct-event-subscribe: owner must be nil or a DefinitionHandle (l2s takes nil)" fail-tok
        end
        events-off @ if
            "[event-bus-disabled] ct-event-subscribe: events are disabled" fail-tok
        end
        pv @ hv @ subscribe
        8 sub-handle cpush
    end
end

word b-event-unsubscribe
    cpop
    with k v in
        k @ 8 == if v @ "event-subscription" map-lookup else 0 end not if
            "ct-event-unsubscribe expects an EventSubscriptionHandle" fail-tok
        end
        nip
        with id in
            nsubs @ for
                subs nsubs @ r@ - 32 * +
                dup @ id @ == over 24 + @ 0 == and if
                    24 + 1 ! 1 cpush-int ret
                end
                drop
            end
            0 cpush-int
        end
    end
end

word b-event-emit
    cpop cpop
    with k v nk nv in
        nk @ 1 != if 1 else nv @ @ 0 == end if
            "ct-event-emit: event name must be a non-empty string" fail-tok
        end
        k @ 7 == if
            k 8 ! v map-make !
        end
        k @ 8 != if
            "ct-event-emit: payload must be a map or nil" fail-tok
        end
        events-off @ if
            "[event-bus-disabled] ct-event-emit: events are disabled" fail-tok
        end
        nv @ str-text v @ ev-publish
        1 cpush-int
    end
end

word b-event-emit-object
    "ct-event-emit-object" cpop-event
    with m in
        m @ @ @ for
            m @ @ m @ @ @ r@ - list-at val@
            with k v in
                k @ 1 != if 1 else
                    v @ str-text "event" s= v @ str-text "payload" s= or v @ str-text "timestamp_ns" s= or not
                end if
                    "ct-event-emit-object: events have only event, timestamp_ns, and payload" fail-tok
                end
            end
        end
        m @ "timestamp_ns" map-lookup if
            drop 0 != if
                "ct-event-emit-object: timestamp_ns must be an integer" fail-tok
            end
        else
            drop drop
        end
        m @ "event" map-lookup drop nip
        dup @ 0 == if
            "ct-event-emit-object: event name must not be empty" fail-tok
        end
        events-off @ if
            "[event-bus-disabled] ct-event-emit-object: events are disabled" fail-tok
        end
        str-text m @ "payload" map-lookup drop nip ev-publish
        1 cpush-int
    end
end

inline word ev-na 0x200009e0 end        # the note of a handler's failure (text, length)
inline word ev-nn 0x200009e8 end

# name-addr name-n sub index --: the note of the handler's failure, made
word ev-fail-note
    ct-tb-n @
    with na nn sb di s in
        "event '" tb-append na @ nn @ tb-append "', subscription " tb-append sb @ @ tb-dec
        ", dispatch index " tb-append di @ tb-dec ", handler '" tb-append
        sb @ 16 + @ str-text tb-append "'" tb-append
        s @ tb-take str-text ev-nn swap ! ev-na swap !
    end
end

# msg-addr msg-n --: a handler failed: at the token dispatched, with the
# note (and not the compile-time stack)
word ev-fail
    ev-na @ ev-nn @ dg-xn swap ! dg-xa swap !
    dg-nostack 1 !
    fail-at-dsp
end

# addr n payload --: the event published: each subscription whose pattern
# matches its name runs its handler with its own copy of it
word ev-publish
    with na nn pl in
        events-off @ nsubs @ 0 == or if
            ret
        end
        now-ns nsubs @ 0 0
        with ts n i di in
            while i @ n @ < do
                subs i @ 32 * +
                with sb in
                    sb @ 24 + @ 0 == if
                        sb @ 8 + @ str-text na @ nn @ glob?
                    else
                        0
                    end
                    if
                        di di @ 1 + !
                        na @ nn @ sb @ di @ ev-fail-note
                        sb @ 16 + @ str-text find-name
                        with h in
                            h @ 0 == if 1 else h @ 104 + @ 0 == h @ 120 + @ 0 == and end
                            h @ if h @ 32 + @ 5 == h @ 112 + @ 3 band or or end
                            if
                                ct-tb-n @
                                with s in
                                    "[event-handler-failed] event handler '" tb-append sb @ 16 + @ str-text tb-append
                                    "' failed: word '" tb-append sb @ 16 + @ str-text tb-append
                                    h @ 0 == if
                                        "' is not defined"
                                    else
                                        h @ 112 + @ 1 band if "' is immediate" else "' is a macro or runtime-only" end
                                    end
                                    tb-append
                                    s @ tb-take str-text ev-fail
                                end
                            end
                            map-make
                            dup "event" 1 na @ nn @ ct-str map-sput
                            dup "timestamp_ns" 0 ts @ map-sput
                            dup "payload" 8 pl @ deep-copy map-sput
                            ct-sp @
                            with ev depth in
                                8 ev @ cpush
                                h @ ct-call
                                ct-sp @ depth @ != if
                                    ct-tb-n @
                                    with s in
                                        "[event-handler-failed] event handler '" tb-append sb @ 16 + @ str-text tb-append
                                        "' failed: stack effect must be 'event --', left " tb-append
                                        ct-sp @ depth @ - 16 / tb-dec " value(s)" tb-append
                                        na @ nn @ sb @ di @ ev-fail-note
                                        s @ tb-take str-text ev-fail
                                    end
                                end
                            end
                        end
                    end
                end
                i i @ 1 + !
            end
        end
    end
end

# entry addr n --: word.compile.begin and compile published (a definition
# starts, its name the token): its name, kind and place
word publish-def
    with e ka kn in
        nsubs @ 0 == events-off @ or if
            ret
        end
        map-make map-make
        with pl loc in
            pl @ "name" 1 e @ @ e @ 8 + @ ct-str map-sput
            pl @ "kind" 1 ka @ kn @ ct-str map-sput
            ct-tb-n @
            with s in
                file @ @ c@ '/' != if
                    s @ ct-tb + 4096 2 79 syscall 0 > if
                        s @ ct-tb +
                        0
                        with p m in
                            while p @ m @ + c@ 0 != do
                                m m @ 1 + !
                            end
                            ct-tb-n s @ m @ + !
                            '/' tb-byte
                        end
                    end
                end
                file @ @ file @ 8 + @ tb-append
                loc @ "path" 1 s @ tb-take map-sput
            end
            loc @ "line" 0 tok-line @ map-sput
            tok @
            with p in
                while p @ file @ 40 + @ > if p @ 1 - c@ '\n' != else 0 end do
                    p p @ 1 - !
                end
                loc @ "column" 0 tok @ p @ - 1 + map-sput
            end
            pl @ "source_location" 8 loc @ map-sput
            pl @ "phase" 1 "begin" ct-str map-sput
            "word.compile.begin" pl @ ev-publish
            "compile" pl @ ev-publish
        end
    end
end

# --: "on-event PATTERN" after a word's definition: the word, compile-only,
# runs with the events the pattern matches
word compile-on-event
    last-entry @
    with e in
        token
        tok-len @ 0 == "{" tok= or "where" tok= or if
            "[parser-directive-invalid] on-event requires an event pattern after the word definition" fail
        end
        e @ 0 == if
            "[parser-directive-invalid] suffix 'on-event' requires a preceding word definition" fail
        end
        e @ 112 + @ 1 band if
            ct-tb-n @
            with s in
                "[definition-modifier-invalid] event listener '" tb-append e @ @ e @ 8 + @ tb-append
                "' must be compile-only" tb-append
                s @ tb-take str-text fail-tok
            end
        end
        on last-on @ !
        nrefs last-nrefs @ !
        pushed -1 !
        e @ 32 + 6 !
        e @ 88 + -1 !
        e @ 112 + dup @ 4 bor !
        events-off @ if
            "[event-bus-disabled] on-event: events are disabled" fail-tok
        end
        tok @ tok-len @
        tok @ c@ '"' == tok-len @ 2 >= and if
            # (a string literal: its text)
            swap 1 + swap 2 -
        end
        dup 0 == if
            "on-event requires a non-empty event pattern" fail-tok
        end
        ct-str e @ @ e @ 8 + @ ct-str subscribe
    end
end

# --: "emit-event NAME": the event published, its payload the name's origin
word compile-emit-event
    token
    tok-len @ 0 == if
        "[parser-directive-invalid] emit-event requires a non-empty event name" fail-tok
    end
    events-off @ if
        "[event-bus-disabled] emit-event: events are disabled" fail-tok
    end
    tok-value token-origin-map map-make
    with o pl in
        pl @ "source-origin" 8 o @ map-sput
        tok @ tok-len @
        tok @ c@ '"' == tok-len @ 2 >= and if
            # (a string literal: its text)
            swap 1 + swap 2 -
        end
        dup 0 == if
            "emit-event requires a non-empty event name" fail-tok
        end
        pl @ ev-publish
    end
end

# entry --: the word run (its body compiled the first time)
# -- n: the compile-time calls that may nest
word ct-max-depth
    opt-ctdepth @ dup 0 == if drop 1000 end
end

word ct-call
    with e in
        e @ 104 + @ 0 == if
            e @ 120 + @ if
                e @ asm-run ret
            end
            e @ 32 + @ 7 == if
                e @ extern-run ret
            end
            "cannot run at compile time" e @ @ e @ 8 + @ file @ tok-line @ fail-at
        end
        ct-calls @ ct-max-depth >= if
            ct-tb-n @
            with s in
                "[ct-recursion-limit] compile-time recursion is too deep: " tb-append ct-max-depth tb-dec
                " nested calls, the last of '" tb-append
                e @ @ e @ 8 + @ tb-append "' (--ct-max-depth raises the limit)" tb-append
                dg-nostack 1 !
                s @ tb-take str-text 0 0 file @ tok-line @ fail-at
            end
        end
        cs-n @ 8 * ct-cstack + e @ !
        cs-n cs-n @ 1 + !
        ct-calls ct-calls @ 1 + !
        e @ 104 + @ ct-code
        ct-lp @ ct-rp @ ct-bind-n @ ct-save-n @
        with cd fp rp bn sn in
            ct-lp fp @ cd @ @ 16 * + !
            cd @ fp @ 0 ct-run
            # (--check-rstack: as l2c, a word run at compile time returns
            # with the return stack as it found it)
            opt-rs @ if ct-rp @ rp @ != else 0 end if
                ct-rp @ rp @ - 16 /
                ct-tb-n @
                with ch s in
                    "[ct-rstack-unbalanced] return stack changed by word '" tb-append e @ @ e @ 8 + @ tb-append "' (" tb-append
                    ch @ 0 > if "+" tb-append end
                    ch @ tb-dec " cells): it " tb-append
                    ch @ 0 > if "leaves cells on" else "removes its caller's cells from" end tb-append
                    " the return stack" tb-append
                    s @ tb-take str-text 0 0 file @ tok-line @ fail-at
                end
            end
            ct-lp fp @ ! ct-rp rp @ !
            ct-bind-n bn @ ! ct-save-n sn @ !
        end
        ct-calls ct-calls @ 1 - !
        cs-n cs-n @ 1 - !
    end
end

# from --: the text emitted since from, read next
word ct-flush
    with s in
        ct-eb-n @ s @ > if
            ct-eb s @ + ct-eb-n @ s @ - ct-str
            ct-eb-n s @ !
            str-text over + push-input
        end
    end
end

# entry args --: the word run where the parser is (a macro with its
# arguments), on a stack of its own; what it emits is read next
word ct-invoke
    ct-floor @ ct-sp @ ct-eb-base @ ct-args @ emit-direct @
    with e args ofl osp oeb oargs odir in
        emit-direct next-direct @ ! next-direct 0 !
        ct-floor ct-sp @ !
        ct-args args @ !
        ct-eb-base ct-eb-n @ !
        e @ ct-call
        ct-eb-base @ ct-flush
        ct-sp osp @ ! ct-floor ofl @ ! ct-args oargs @ ! ct-eb-base oeb @ !
        emit-direct odir @ !
    end
end

# --: what compile-time code emitted, read before what it reads of the
# input, when it runs for compile-time (an immediate word's or a macro's
# is read after it, as in l2c)
word flush-direct
    emit-direct @ if
        ct-eb-base @ ct-flush
    end
end

# entry --: a macro of code: its arguments (a token, or a quotation as
# Syntax) and its body run
word ct-expand-macro
    with e in
        e @ 56 + @ @ 16 * 16 + ct-alloc
        with args in
            e @ 56 + @ @ for
                token
                tok-len @ 0 == if
                    "missing macro argument" fail
                end
                args @ e @ 56 + @ @ r@ - 16 * +
                tok @ c@ '`' == if
                    4 tok @ 1 + tok-len @ 2 - ct-str val!
                else
                    3 tok-value val!
                end
            end
            e @ ctx-push
            e @ args @ ct-invoke
            nctx nctx @ 1 - !
        end
    end
end

# The words of the compiler's dictionary: a definition of each at the
# entry e (its body's record, at 104).
# entry --: the body's place, as the token after the name starts it
word ct-record cur @ lineno @ ct-record-at end

# entry start line --
word ct-record-at
    72 ct-alloc
    with e s l r in
        r @ 56 + rw-epoch @ !
        r @ 64 + 0 !
        r @ s @ !
        r @ 8 + src-end @ !
        r @ 16 + l @ !
        r @ 24 + file @ !
        e @ 104 + r @ !
    end
end

# -- flag: the word being defined (its name read) ends with an end that
# immediate or compile-only follows; then the input is after that end
word ct-word-ahead?
    cur @ src-end @ lineno @ mdepth @ tok @ tok-len @ tok-line @ 0 0 0 0 0
    with c e l d t n tl seen ac ae al ad in
        begin
            token
            tok-len @ 0 == if
                break
            end
            "word" tok= ":asm" tok= or "macro" tok= or "const" tok= or "extern" tok= or
            "import" tok= or "inline" tok= or "struct" tok= or "cstruct" tok= or "cunion" tok= or
            "callback" tok= or "cimport" tok= or "priority" tok= or if
                break
            end
            seen @ if
                "immediate" tok= "compile-only" tok= or "on-event" tok= or if
                    cur ac @ ! src-end ae @ ! lineno al @ ! mdepth ad @ !
                    rd-tok et-a @ ! rd-len et-n @ ! rd-line et-l @ !
                    1 ret
                end
            end
            "end" tok= seen swap !
            seen @ if
                ac cur @ ! ae src-end @ ! al lineno @ ! ad mdepth @ !
                et-a tok @ ! et-n tok-len @ ! et-l tok-line @ !
            end
        again
        cur c @ ! src-end e @ ! lineno l @ ! mdepth d @ !
        tok t @ ! tok-len n @ ! tok-line tl @ !
        0
    end
end

# ---- Built-ins

# addr n -- id: the built-in of that name (0: none)
word ct-builtin-id
    match
        ["dup"] => 1 ["drop"] => 2 ["swap"] => 3 ["over"] => 4 ["rot"] => 5
        ["-rot"] => 6 ["nip"] => 7 ["tuck"] => 8 ["2dup"] => 9 ["2drop"] => 10
        ["pick"] => 11 [">r"] => 12 ["r>"] => 13 ["r@"] => 14 ["rdrop"] => 15
        ["rpick"] => 16 ["rswap"] => 17
        ["+"] => 20 ["-"] => 21 ["*"] => 22 ["/"] => 23 ["%"] => 24
        ["=="] => 25 ["!="] => 26 ["<"] => 27 [">"] => 28 ["<="] => 29
        [">="] => 30 ["and"] => 31 ["or"] => 32 ["not"] => 33 ["band"] => 34
        ["bor"] => 35 ["shl"] => 36 ["shr"] => 37 ["neg"] => 38 ["abs"] => 39
        ["min"] => 40 ["max"] => 41 ["@"] => 42 ["!"] => 43
        ["string-append"] => 50 ["string-length"] => 51 ["string-equal?"] => 52
        ["string-split"] => 53 ["string-starts-with?"] => 54 ["string-ends-with?"] => 55
        ["string-contains?"] => 56 ["int>string"] => 57 ["try-string>int"] => 58
        ["identifier?"] => 59 ["string-join"] => 60 ["string-strip"] => 61
        ["string-lower"] => 62 ["string-upper"] => 63 ["string-utf8-length"] => 64
        ["string-replace"] => 65 ["lexeme"] => 66
        ["list-new"] => 70 ["list-append"] => 71 ["list-get"] => 72 ["list-set"] => 73
        ["list-length"] => 74 ["list-empty?"] => 75 ["list-pop"] => 76
        ["list-pop-front"] => 77 ["list-peek-front"] => 78 ["list-push-front"] => 79
        ["list-last"] => 80 ["list-clear"] => 81 ["list-reverse"] => 82
        ["list-clone"] => 83 ["list-extend"] => 84 ["list-contains?"] => 85
        ["list-find"] => 86 ["list-insert"] => 87 ["list-remove"] => 88
        ["list-slice"] => 89 ["list-deep-clone"] => 99
        ["token-lexeme"] => 90 ["token-with-lexeme"] => 91 ["token-line"] => 92
        ["token?"] => 93 ["list>syntax"] => 94 ["syntax>list"] => 95
        ["syntax-concat"] => 96 ["syntax-length"] => 97 ["token-column"] => 98
        ["source-cursor-new"] => 100 ["source-cursor-peek"] => 101
        ["source-cursor-eof?"] => 102 ["source-cursor-read"] => 103
        ["source-cursor-pos"] => 104 ["source-cursor-slice"] => 105
        ["source-cursor-set-pos"] => 106
        ["ct-parser-consume"] => 110 ["ct-parser-peek"] => 111 ["ct-parser-eof?"] => 112
        ["ct-output-append-data"] => 113 ["ct-output-append-bss"] => 114 ["emit"] => 115
        ["ct-parser-current"] => 116 ["ct-parser-inject"] => 117 ["ct-parser-error"] => 118
        ["ct-definition-exists?"] => 150 ["ct-definition-list-names"] => 151
        ["ct-definition-list-names-prefix"] => 152 ["ct-macro-get-by-name"] => 153
        ["ct-macro-set-by-name"] => 154 ["ct-definition-set-body-by-name"] => 155
        ["ct-definition-prefer-l2-by-name"] => 156 ["ct-definition-asm-by-name"] => 157
        ["ct-definition-body-by-name"] => 158
        ["ct-control-frame-new"] => 160 ["ct-control-set"] => 161 ["ct-control-get"] => 162
        ["ct-control-get?"] => 163 ["ct-control-add-close-op"] => 164 ["ct-control-push"] => 165
        ["ct-control-pop"] => 166 ["ct-control-peek"] => 167 ["ct-control-depth"] => 168
        ["ct-label-new"] => 169 ["ct-op-emit"] => 170 ["ct-parser-register-block-opener"] => 171
        ["ct-control-register-override"] => 172 ["ct-control-unregister-override"] => 173
        ["ct-parser-last-line"] => 174
        ["ct-rewrite-add-reader"] => 180 ["ct-rewrite-add-reader-named"] => 181
        ["ct-rewrite-add-grammar"] => 182 ["ct-rewrite-add-grammar-named"] => 183
        ["ct-rewrite-remove"] => 184 ["ct-rewrite-clear-reader"] => 185
        ["ct-rewrite-clear-grammar"] => 186 ["ct-rewrite-list-reader"] => 187
        ["ct-rewrite-list-grammar"] => 188 ["ct-rewrite-set-loop-detection"] => 189
        ["ct-rewrite-loop-detection?"] => 190 ["ct-rewrite-get-loop-reports"] => 191
        ["ct-rewrite-clear-loop-reports"] => 192 ["ct-rewrite-set-max-steps"] => 193
        ["ct-rewrite-get-max-steps"] => 194 ["ct-rewrite-set-pipeline-active"] => 195
        ["ct-rewrite-list-active-pipelines"] => 196 ["ct-rewrite-scope-push"] => 197
        ["ct-rewrite-scope-pop"] => 198 ["ct-rewrite-run-on-list"] => 199
        ["ct-rewrite-dry-run"] => 200 ["ct-rewrite-rule-set-priority"] => 201
        ["ct-rewrite-rule-set-enabled"] => 202 ["ct-rewrite-rule-set-pipeline"] => 203
        ["ct-rewrite-rule-set-guard"] => 204 ["ct-rewrite-rule-get-priority"] => 205
        ["ct-rewrite-rule-get-enabled"] => 206 ["ct-rewrite-rule-get-pipeline"] => 207
        ["ct-rewrite-rule-get-guard"] => 208 ["ct-definition-unregister-by-name"] => 209
        ["ct-parser-remaining"] => 210 ["ct-expansion-get-depth-limit"] => 211
        ["ct-expansion-set-depth-limit"] => 212
        ["ct-lang-create"] => 213 ["ct-lang-exists?"] => 214 ["ct-lang-activate"] => 215
        ["ct-lang-deactivate"] => 216 ["ct-lang-status"] => 217 ["ct-lang-register-macro"] => 218
        ["ct-lang-register-word"] => 219 ["ct-lang-add-token-hook"] => 220
        ["ct-lang-remove-token-hook"] => 221 ["ct-lang-add-grammar-rewrite-named"] => 222
        ["ct-lang-add-reader-rewrite-named"] => 223 ["ct-lang-list"] => 224
        ["ct-lang-list-active"] => 225 ["ct-lang-set-meta"] => 226 ["ct-lang-get-meta"] => 227
        ["ct-lang-set-token-hook-priority"] => 228 ["ct-lang-set-token-hook-enabled"] => 229
        ["ct-lang-set-resource-priority"] => 230 ["ct-lang-get-resource-priority"] => 231
        ["ct-lang-unregister-resource"] => 232 ["ct-lang-remove"] => 233 ["ct-lang-active?"] => 234
        ["ct-parser-set-token-hook"] => 235 ["ct-parser-clear-token-hook"] => 236
        ["ct-output-append-text-preamble"] => 237 ["ct-output-set-text-preamble"] => 238
        ["ct-output-clear-text-preamble"] => 239 ["ct-output-set-data"] => 240
        ["ct-output-clear-data"] => 241 ["ct-output-set-bss"] => 242 ["ct-output-clear-bss"] => 243
        ["syntax-get"] => 244 ["syntax-slice"] => 245 ["ct-parser-collect-until"] => 246
        ["ct-parser-collect-balanced"] => 247 ["ct-parser-expected"] => 248
        ["event-new"] => 249 ["event-name"] => 250 ["event-payload"] => 251
        ["event-payload-get"] => 252 ["event-payload-set"] => 253 ["event-timestamp"] => 254
        ["ct-event-subscribe"] => 255 ["ct-event-unsubscribe"] => 256 ["ct-event-emit"] => 257
        ["ct-event-emit-object"] => 258 ["ct-event-enabled?"] => 259 ["ct-event-set-enabled"] => 260
        ["ct-event-stream-enabled?"] => 261 ["ct-event-stream-set-enabled"] => 262 ["repr"] => 263
        ["ct-parser-get-pos"] => 264 ["ct-parser-set-pos"] => 265
        ["ct-rng-seed"] => 266 ["ct-rng-int"] => 267 ["ct-rng-range"] => 268
        ["ct-definition-clone-by-name"] => 269 ["ct-definition-rename-by-name"] => 270
        ["ct-definition-predeclare-all"] => 271
        ["ct-recovery-list-restore-points"] => 272 ["ct-recovery-get-restore-point"] => 273
        ["ct-recovery-jump"] => 274 ["ct-recovery-resume"] => 275
        ["ct-recovery-get-retry-limit"] => 276 ["ct-recovery-set-retry-limit"] => 277
        ["diagnostic-severity"] => 278 ["diagnostic-code"] => 279 ["diagnostic-category"] => 280
        ["diagnostic-phase"] => 281 ["diagnostic-message"] => 282 ["diagnostic-primary"] => 283
        ["diagnostic-related"] => 284 ["ct-definition-register-source"] => 285
        ["ct-diagnostic-error"] => 286 ["ct-diagnostic-error-at"] => 287 ["ct-parser-error-at"] => 288
        ["ct-diagnostic-warning"] => 289 ["ct-diagnostic-note"] => 290 ["ct-diagnostic-list"] => 291
        ["ct-diagnostic-raise"] => 292 ["diagnostic-new"] => 293 ["i"] => 294
        ["token-origin"] => 295 ["token-from-origin"] => 296 ["token-slice"] => 297
        ["token-expansion-chain"] => 298 ["source-origin-path"] => 299 ["source-origin-start"] => 300
        ["source-origin-end"] => 301 ["source-origin-start-line"] => 302
        ["source-origin-start-column"] => 303 ["source-origin-end-line"] => 304
        ["source-origin-end-column"] => 305 ["expansion-frame-kind"] => 306
        ["expansion-frame-name"] => 307 ["expansion-frame-call-site"] => 308
        ["expansion-frame-definition-origin"] => 309 ["source-cursor-span"] => 310
        ["ct-macro-get"] => 311 ["ct-macro-set"] => 312 ["ct-definition-set-body"] => 313
        ["ct-definition-prefer-l2"] => 314 ["ct-definition-asm"] => 315 ["ct-definition-body"] => 316
        ["ct-definition-clone"] => 317 ["ct-definition-rename"] => 318
        ["ct-definition-unregister"] => 319 ["ct-definition-get"] => 320
        ["ct-definition-get-by-name"] => 321 ["ct-definition-source"] => 322
        ["ct-definition-source-by-name"] => 323 ["ct-definition-set-priority"] => 324
        ["ct-definition-set-priority-by-name"] => 325 ["ct-definition-set-flags"] => 326
        ["ct-definition-set-flags-by-name"] => 327 ["ct-definition-set-asm"] => 328
        ["ct-definition-set-asm-by-name"] => 329 ["ct-definition-candidates"] => 330
        ["ct-definition-effect"] => 331 ["ct-definition-set-effect"] => 332
        ["ct-parser-checkpoint"] => 333 ["ct-parser-restore"] => 334
        ["ct-parser-session-begin"] => 335 ["ct-parser-session-commit"] => 336
        ["ct-parser-session-rollback"] => 337 ["ct-parser-slice"] => 338 ["ct-parser-tail"] => 339
        ["ct-parser-unregister-block-opener"] => 340 ["ct-macro-context"] => 341
        ["ct-tokenizer-get-config"] => 342 ["ct-tokenizer-set-config"] => 343
        ["ct-tokenizer-run"] => 344 ["__meta-runtime-source"] => 345
        ["nil"] => 120 ["nil?"] => 121 ["gensym"] => 122 ["static-assert"] => 123
        ["map-new"] => 130 ["map-set"] => 131 ["map-get"] => 132 ["map-has?"] => 133
        ["map-length"] => 134 ["map-empty?"] => 135 ["map-clear"] => 136
        ["map-keys"] => 137 ["map-values"] => 138 ["map-clone"] => 139
        ["map-delete"] => 140 ["map-merge"] => 141
        [_] => 0
    end
end

# a value's copy pushed
word cpush-at val@ cpush end

# -- bk bp ak ap: the two top values
word cpop2
    cpop cpop
    with bk bp ak ap in
        bk @ bp @ ak @ ap @
    end
end

# -- b a: two integers
word cpop-ints cpop-int cpop-int end

word b-swap
    cpop2
    with bk bp ak ap in
        bk @ bp @ cpush ak @ ap @ cpush
    end
end

word b-rot
    cpop cpop cpop
    with ck cp bk bp ak ap in
        bk @ bp @ cpush ck @ cp @ cpush ak @ ap @ cpush
    end
end

word b-unrot
    cpop cpop cpop
    with ck cp bk bp ak ap in
        ck @ cp @ cpush ak @ ap @ cpush bk @ bp @ cpush
    end
end

word b-tuck
    cpop2
    with bk bp ak ap in
        bk @ bp @ cpush ak @ ap @ cpush bk @ bp @ cpush
    end
end

# kind payload -- n: the cell a value is for ==: an integer itself, a
# string its length
word eq-cell
    swap 1 == if
        @
    end
end

word b-eq
    cpop2
    with bk bp ak ap in
        ak @ 0 == bk @ 0 == and if
            ap @ bp @ == cpush-int ret
        end
        ak @ 1 == bk @ 1 == or if
            ak @ ap @ eq-cell bk @ bp @ eq-cell == cpush-int ret
        end
        ct-tb-n @
        with s in
            ak @ ap @ ct-text bk @ bp @ ct-text s=
            ct-tb-n s @ !
            cpush-int
        end
    end
end

word b-div
    cpop-ints
    over 0 == if
        "integer division by zero at compile time" fail-tok
    end
end

# The value a local's address holds
# (a local's value, or a cell of memory at an integer address)
word b-fetch
    cpop swap
    with v k in
        k @ 0 == if
            v @ @ cpush-int ret
        end
        k @ 6 != if
            k @ v @ 6 ct-kind-error
        end
        v @ cpush-at
    end
end

word b-store
    cpop cpop
    with k v ak a in
        ak @ 0 == if
            # (a string as its address, nil as 0, another value as its handle)
            k @ 0 == if
                a @ v @ ! ret
            end
            k @ 1 == if
                a @ v @ 8 + ! ret
            end
            k @ 7 == if
                a @ 0 ! ret
            end
            a @ 0x4c32 48 shl k @ 32 shl bor v @ bor ! ret
        end
        ak @ 6 != if
            ak @ a @ 6 ct-kind-error
        end
        a @ k @ v @ val!
    end
end

# strings

word cpop-text 1 cpop-kind str-text end

word b-string-append
    cpop-text cpop-text
    ct-tb-n @
    with ba bn aa an s in
        aa @ an @ tb-append ba @ bn @ tb-append
        1 s @ tb-take cpush
    end
end

word b-string-split
    cpop-text cpop-text list-make 0
    with sa sn ta tn l i in
        sn @ 0 == if
            "string-split: the separator is empty" fail-tok
        end
        ta @
        with st in
            while i @ sn @ + tn @ <= do
                ta @ i @ + sn @ sa @ sn @ s= if
                    l @ 1 st @ ta @ i @ + st @ - ct-str list-push
                    i i @ sn @ + !
                    st ta @ i @ + !
                else
                    i i @ 1 + !
                end
            end
            l @ 1 st @ ta @ tn @ + st @ - ct-str list-push
        end
        2 l @ cpush
    end
end

# addr n prefix-addr prefix-n -- flag
word starts-with?
    with a n pa pn in
        pn @ n @ > if
            0 ret
        end
        a @ pn @ pa @ pn @ s=
    end
end

word b-starts-with
    cpop-text cpop-text 2swap-texts starts-with? cpush-int
end

# pa pn ta tn -- ta tn pa pn
word 2swap-texts
    with pa pn ta tn in
        ta @ tn @ pa @ pn @
    end
end

word b-ends-with
    cpop-text cpop-text
    with sa sn ta tn in
        sn @ tn @ > if
            0 cpush-int ret
        end
        ta @ tn @ + sn @ - sn @ sa @ sn @ s= cpush-int
    end
end

word b-contains
    cpop-text cpop-text 0
    with sa sn ta tn i in
        while i @ sn @ + tn @ <= do
            ta @ i @ + sn @ sa @ sn @ s= if
                1 cpush-int ret
            end
            i i @ 1 + !
        end
        0 cpush-int
    end
end

word b-int-string
    cpop-int ct-tb-n @
    with v s in
        v @ tb-dec
        1 s @ tb-take cpush
    end
end

word b-try-int
    cpop-text tok @ tok-len @
    with a n ot otl in
        tok a @ ! tok-len n @ !
        parse-number
        tok ot @ ! tok-len otl @ !
        swap cpush-int cpush-int
    end
end

word b-identifier
    cpop
    with k v in
        # (a token: its lexeme)
        k @ 3 == if
            v v @ @ ! k 1 !
        end
        k @ 1 != if
            0 cpush-int ret
        end
        v @ str-text
        with a n in
            n @ 0 == if
                0 cpush-int ret
            end
            a @ c@ digit-value 10 < if
                0 cpush-int ret
            end
            n @ for
                a @ n @ + r@ - c@
                with c in
                    c @ alnum? c @ '_' == or not if
                        0 cpush-int ret
                    end
                end
            end
            1 cpush-int
        end
    end
end

word b-string-join
    cpop-text 2 cpop-kind ct-tb-n @
    with sa sn l s in
        l @ @ for
            l @ l @ @ r@ - list-at val@
            swap 1 != if
                "string-join: a value that is not a string" fail-tok
            end
            str-text tb-append
            r@ 1 > if
                sa @ sn @ tb-append
            end
        end
        1 s @ tb-take cpush
    end
end

# lists

word b-list-new 2 list-make cpush end

word b-list-append
    cpop 2 cpop-kind
    with k v l in
        l @ k @ v @ list-push
        2 l @ cpush
    end
end

word b-list-get
    cpop-int 2 cpop-kind swap list-at cpush-at
end

word b-list-set
    cpop cpop-int 2 cpop-kind
    with k v i l in
        l @ i @ list-at k @ v @ val!
        2 l @ cpush
    end
end

# list -- (the list) value found?: the last or first value taken
word list-take
    with l front in
        2 l @ cpush
        l @ @ 0 == if
            7 0 cpush 0 cpush-int ret
        end
        front @ if
            l @ 0 list-at cpush-at
            l @ 16 + @ 16 + l @ 16 + @ l @ @ 1 - 16 * copy-bytes
        else
            l @ l @ @ 1 - list-at cpush-at
        end
        l @ l @ @ 1 - !
        1 cpush-int
    end
end

word b-list-push-front
    cpop 2 cpop-kind
    with k v l in
        l @ 7 0 list-push
        l @ @ 1 - for
            l @ r@ list-at
            l @ r@ 1 - list-at val@ val!
        end
        l @ 0 list-at k @ v @ val!
        2 l @ cpush
    end
end

word b-list-reverse
    2 cpop-kind 0
    with l i in
        while i @ l @ @ i @ - 1 - < do
            l @ i @ list-at val@ l @ l @ @ i @ - 1 - list-at val@
            l @ i @ list-at rot rot val!
            l @ l @ @ i @ - 1 - list-at rot rot val!
            i i @ 1 + !
        end
        2 l @ cpush
    end
end

word b-list-extend
    2 cpop-kind 2 cpop-kind
    with src dst in
        src @ @
        with k in
            k @ for
                dst @ src @ k @ r@ - list-at val@ list-push
            end
        end
        2 dst @ cpush
    end
end

word b-list-clone
    2 cpop-kind list-copy 2 swap cpush
end

# list -- list': a copy (the values themselves shared)
word list-copy
    list-make 0
    with src l i in
        while i @ src @ @ < do
            l @ src @ i @ list-at val@ list-push
            i i @ 1 + !
        end
        l @
    end
end

# list i --: value i taken out, the ones after it moved down
word list-delete
    with l i in
        l @ 16 + @ i @ 16 * +
        dup 16 + swap l @ @ i @ - 1 - 16 * copy-bytes
        l @ l @ @ 1 - !
    end
end

# ak ap bk bp -- flag: the values are equal, as l2c compares them in
# list-find and a map's keys (strings and tokens by their text, lists and
# maps by their values)
word val-eq?
    with ak ap bk bp in
        ak @ bk @ != if
            0 ret
        end
        ak @
        match
            [7] => 1
            [1] => ap @ str-text bp @ str-text s=
            [3] => ap @ @ str-text bp @ @ str-text s=
            [4] => ap @ str-text bp @ str-text s=
            [2] => ap @ bp @ list-eq?
            [8] => ap @ bp @ map-eq?
            [_] => ap @ bp @ ==
        end
    end
end

word list-eq?
    0
    with a b i in
        a @ @ b @ @ != if
            0 ret
        end
        while i @ a @ @ < do
            a @ i @ list-at val@ b @ i @ list-at val@ val-eq? not if
                0 ret
            end
            i i @ 1 + !
        end
        1
    end
end

# list kind payload -- i: the first value equal to it, or -1
word list-index
    0
    with l k v i in
        while i @ l @ @ < do
            l @ i @ list-at val@ k @ v @ val-eq? if
                i @ ret
            end
            i i @ 1 + !
        end
        -1
    end
end

# A map is its keys' list and its values' list, in the order the keys were
# first set.

word map-make
    16 ct-alloc
    dup list-make !
    dup 8 + list-make !
end

# kind payload -- kind payload: a key (a string, an integer or nil)
word map-key-check
    over dup 0 == over 1 == or swap 7 == or not if
        "compile-time code: a map's key is a string, an integer or nil" fail-tok
    end
end

# map kind payload -- i: the key's index, or -1
word map-find
    rot @ rot rot list-index
end

# map kk kp vk vp --
word map-put
    with m kk kp vk vp in
        m @ kk @ kp @ map-find
        dup 0 >= if
            m @ 8 + @ swap list-at vk @ vp @ val!
        else
            drop
            m @ @ kk @ kp @ list-push
            m @ 8 + @ vk @ vp @ list-push
        end
    end
end

word map-eq?
    0
    with a b i in
        a @ @ @ b @ @ @ != if
            0 ret
        end
        while i @ a @ @ @ < do
            b @ a @ @ i @ list-at val@ map-find
            dup 0 < if
                drop 0 ret
            end
            b @ 8 + @ swap list-at val@ a @ 8 + @ i @ list-at val@ val-eq? not if
                0 ret
            end
            i i @ 1 + !
        end
        1
    end
end

word b-map-set
    cpop cpop map-key-check 8 cpop-kind
    with vk vp kk kp m in
        m @ kk @ kp @ vk @ vp @ map-put
        8 m @ cpush
    end
end

word b-map-get
    cpop map-key-check 8 cpop-kind
    with kk kp m in
        m @ kk @ kp @ map-find
        dup 0 < if
            drop 7 0 cpush 0 cpush-int ret
        end
        m @ 8 + @ swap list-at cpush-at 1 cpush-int
    end
end

word b-map-has
    cpop map-key-check 8 cpop-kind rot rot map-find 0 >= cpush-int
end

word b-map-delete
    cpop map-key-check 8 cpop-kind
    with kk kp m in
        m @ kk @ kp @ map-find
        with i in
            i @ 0 >= if
                m @ @ i @ list-delete
                m @ 8 + @ i @ list-delete
            end
            8 m @ cpush i @ 0 >= cpush-int
        end
    end
end

word b-map-merge
    8 cpop-kind 8 cpop-kind 0
    with src dst i in
        src @ dst @ != if
            while i @ src @ @ @ < do
                dst @ src @ @ i @ list-at val@ src @ 8 + @ i @ list-at val@ map-put
                i i @ 1 + !
            end
        end
        8 dst @ cpush
    end
end

word b-map-clone
    8 cpop-kind
    16 ct-alloc
    with m o in
        o @ m @ @ list-copy !
        o @ 8 + m @ 8 + @ list-copy !
        8 o @ cpush
    end
end

# list -- list': lists and maps in it copied too
word list-deep
    list-make 0
    with l o i in
        while i @ l @ @ < do
            o @ l @ i @ list-at val@ deep-copy list-push
            i i @ 1 + !
        end
        o @
    end
end

# kind payload -- kind: of a handle in the value (9 rewrite, 10 token hook,
# 11 definition; 0 none)
word handle-kind-in
    with k v in
        k @ 9 >= k @ 11 <= and if
            k @ ret
        end
        k @ 8 == if
            2 v @ 8 + @ handle-kind-in ret
        end
        k @ 2 == if
            v @ @ for
                v @ v @ @ r@ - list-at dup @ swap 8 + @ handle-kind-in
                dup if
                    ret
                end
                drop
            end
        end
        0
    end
end

# kind payload -- kind payload'
word deep-copy
    with k v in
        k @ 2 == if
            2 v @ list-deep ret
        end
        k @ 8 == if
            16 ct-alloc
            dup v @ @ list-copy !
            dup 8 + v @ 8 + @ list-deep !
            8 swap ret
        end
        k @ v @
    end
end

word b-list-find
    cpop 2 cpop-kind rot rot list-index
    dup cpush-int 0 >= cpush-int
end

word b-list-insert
    cpop cpop-int 2 cpop-kind
    with k v i l in
        i @ 0 < if
            i i @ l @ @ + !
        end
        i @ 0 < i @ l @ @ > or if
            "list-insert: an index out of range" fail-tok
        end
        l @ 7 0 list-push
        l @ @ 1 - i @ - for
            l @ i @ r@ + list-at
            l @ i @ r@ + 1 - list-at val@ val!
        end
        l @ i @ list-at k @ v @ val!
        2 l @ cpush
    end
end

word b-list-remove
    cpop-int 2 cpop-kind
    with i l in
        i l @ i @ list-norm !
        l @ i @ list-at val@
        l @ i @ list-delete
        2 l @ cpush cpush
    end
end

# i n -- i': a slice's bound (from the end when negative), inside the list
word slice-bound
    with i n in
        i @ 0 < if
            i i @ n @ + !
            i @ 0 < if
                i 0 !
            end
        end
        i @ n @ min
    end
end

word b-list-slice
    cpop-int cpop-int 2 cpop-kind list-make
    with e s l o in
        s @ l @ @ slice-bound e @ l @ @ slice-bound
        with from upto in
            while from @ upto @ < do
                o @ l @ from @ list-at val@ list-push
                from from @ 1 + !
            end
        end
        2 o @ cpush
    end
end

# cp -- flag: white space, as l2c's string-strip takes it
word ws-cp?
    with c in
        c @ 9 >= c @ 13 <= and c @ 32 == or c @ 0x85 == or c @ 0xa0 == or
        c @ 0x1680 == or c @ 0x2000 >= c @ 0x200a <= and or c @ 0x2028 == or
        c @ 0x2029 == or c @ 0x202f == or c @ 0x205f == or c @ 0x3000 == or
    end
end

word b-string-strip
    cpop-text
    with a n in
        a @ n @ +
        with e in
            while a @ e @ < if a @ utf8-value ws-cp? else 0 end do
                a a @ a @ utf8-len + !
            end
            a @ a @
            with p last in
                while p @ e @ < do
                    p @ utf8-value ws-cp? not
                    p p @ p @ utf8-len + !
                    if
                        last p @ !
                    end
                end
                1 a @ last @ a @ - ct-str cpush
            end
        end
    end
end

# up --: string-upper (1) or string-lower (0), of ASCII letters
word b-string-case
    cpop-text ct-tb-n @
    with up a n s in
        n @ for
            a @ n @ + r@ - c@
            with c in
                up @ c @ 'a' >= and c @ 'z' <= and if
                    c c @ 32 - !
                end
                up @ not c @ 'A' >= and c @ 'Z' <= and if
                    c c @ 32 + !
                end
                c @ tb-byte
            end
        end
        1 s @ tb-take cpush
    end
end

word b-string-replace
    cpop-text cpop-text cpop-text ct-tb-n @ 0
    with ra rn oa on ta tn s i in
        on @ 0 == if
            "string-replace: the text to replace is empty" fail-tok
        end
        while i @ tn @ < do
            ta @ i @ + tn @ i @ - oa @ on @ starts-with? if
                ra @ rn @ tb-append
                i i @ on @ + !
            else
                ta @ i @ + c@ tb-byte
                i i @ 1 + !
            end
        end
        1 s @ tb-take cpush
    end
end

word b-lexeme
    cpop
    with k v in
        k @ 3 == if
            1 v @ @ cpush ret
        end
        k @ 1 == if
            1 v @ cpush ret
        end
        "lexeme: expected a token or a string" fail-tok
    end
end

# list --: its tokens read next
word b-inject
    flush-direct
    2 cpop-kind ct-tb-n @
    with l s in
        l @ @ for
            l @ l @ @ r@ - list-at val@
            over 3 != if
                "ct-parser-inject: a value that is not a token" fail-tok
            end
            ct-render 32 tb-byte
        end
        at-end @ if
            ct-tb s @ + tail tail-n @ + ct-tb-n @ s @ - copy-bytes
            tail-n tail-n @ ct-tb-n @ s @ - + !
            ct-tb-n s @ !
            ret
        end
        s @ tb-take str-text over + push-input
    end
end

# ---- Definitions and macros as values

# a1 n1 a2 n2 -- flag: text 1 sorts before text 2 (by bytes)
word text<
    0
    with a1 n1 a2 n2 i in
        while i @ n1 @ < i @ n2 @ < and do
            a1 @ i @ + c@ a2 @ i @ + c@
            over over != if
                < ret
            end
            drop drop
            i i @ 1 + !
        end
        n1 @ n2 @ <
    end
end

# list rec --: the string into the sorted list of strings
word sorted-insert
    with l s in
        l @ 7 0 list-push
        l @ @ 1 -
        with i in
            begin
                i @ 0 == if
                    break
                end
                l @ i @ 1 - list-at 8 + @ str-text s @ str-text text< if
                    break
                end
                l @ i @ list-at l @ i @ 1 - list-at val@ val!
                i i @ 1 - !
            again
            l @ i @ list-at 1 s @ val!
        end
    end
end

# prefix-addr prefix-n list --: the names of l2c's compile-time built-ins
# (words of its dictionary, so listed by ct-definition-list-names) that start
# with the prefix, into the sorted list
word add-builtins
    with pa pn l in
        "CT __meta-runtime-source ct-control-add-close-op ct-control-depth " pa @ pn @ l @ add-builtin-names
        "ct-control-frame-new ct-control-get ct-control-get? ct-control-peek " pa @ pn @ l @ add-builtin-names
        "ct-control-pop ct-control-push ct-control-register-override ct-control-set " pa @ pn @ l @ add-builtin-names
        "ct-control-unregister-override ct-definition-asm ct-definition-asm-by-name " pa @ pn @ l @ add-builtin-names
        "ct-definition-body ct-definition-body-by-name ct-definition-candidates " pa @ pn @ l @ add-builtin-names
        "ct-definition-clone ct-definition-clone-by-name ct-definition-effect " pa @ pn @ l @ add-builtin-names
        "ct-definition-exists? ct-definition-get ct-definition-get-by-name " pa @ pn @ l @ add-builtin-names
        "ct-definition-list-names ct-definition-list-names-prefix " pa @ pn @ l @ add-builtin-names
        "ct-definition-predeclare-all ct-definition-prefer-l2 " pa @ pn @ l @ add-builtin-names
        "ct-definition-prefer-l2-by-name ct-definition-register-source " pa @ pn @ l @ add-builtin-names
        "ct-definition-rename ct-definition-rename-by-name ct-definition-set-asm " pa @ pn @ l @ add-builtin-names
        "ct-definition-set-asm-by-name ct-definition-set-body " pa @ pn @ l @ add-builtin-names
        "ct-definition-set-body-by-name ct-definition-set-effect " pa @ pn @ l @ add-builtin-names
        "ct-definition-set-flags ct-definition-set-flags-by-name " pa @ pn @ l @ add-builtin-names
        "ct-definition-set-priority ct-definition-set-priority-by-name " pa @ pn @ l @ add-builtin-names
        "ct-definition-source ct-definition-source-by-name ct-definition-unregister " pa @ pn @ l @ add-builtin-names
        "ct-definition-unregister-by-name ct-diagnostic-error " pa @ pn @ l @ add-builtin-names
        "ct-diagnostic-error-at ct-diagnostic-list ct-diagnostic-note " pa @ pn @ l @ add-builtin-names
        "ct-diagnostic-raise ct-diagnostic-warning ct-event-emit " pa @ pn @ l @ add-builtin-names
        "ct-event-emit-object ct-event-enabled? ct-event-set-enabled " pa @ pn @ l @ add-builtin-names
        "ct-event-stream-enabled? ct-event-stream-set-enabled ct-event-subscribe " pa @ pn @ l @ add-builtin-names
        "ct-event-unsubscribe ct-expansion-get-depth-limit " pa @ pn @ l @ add-builtin-names
        "ct-expansion-set-depth-limit ct-label-new ct-lang-activate ct-lang-active? " pa @ pn @ l @ add-builtin-names
        "ct-lang-add-grammar-rewrite-named ct-lang-add-reader-rewrite-named " pa @ pn @ l @ add-builtin-names
        "ct-lang-add-token-hook ct-lang-create ct-lang-deactivate ct-lang-exists? " pa @ pn @ l @ add-builtin-names
        "ct-lang-get-meta ct-lang-get-resource-priority ct-lang-list " pa @ pn @ l @ add-builtin-names
        "ct-lang-list-active ct-lang-register-macro ct-lang-register-word " pa @ pn @ l @ add-builtin-names
        "ct-lang-remove ct-lang-remove-token-hook ct-lang-set-meta " pa @ pn @ l @ add-builtin-names
        "ct-lang-set-resource-priority ct-lang-set-token-hook-enabled " pa @ pn @ l @ add-builtin-names
        "ct-lang-set-token-hook-priority ct-lang-status ct-lang-unregister-resource " pa @ pn @ l @ add-builtin-names
        "ct-macro-context ct-macro-get ct-macro-get-by-name ct-macro-set " pa @ pn @ l @ add-builtin-names
        "ct-macro-set-by-name ct-op-emit ct-output-append-bss ct-output-append-data " pa @ pn @ l @ add-builtin-names
        "ct-output-append-text-preamble ct-output-clear-bss ct-output-clear-data " pa @ pn @ l @ add-builtin-names
        "ct-output-clear-text-preamble ct-output-set-bss ct-output-set-data " pa @ pn @ l @ add-builtin-names
        "ct-output-set-text-preamble ct-parser-checkpoint " pa @ pn @ l @ add-builtin-names
        "ct-parser-clear-token-hook ct-parser-collect-balanced " pa @ pn @ l @ add-builtin-names
        "ct-parser-collect-until ct-parser-consume ct-parser-current ct-parser-eof? " pa @ pn @ l @ add-builtin-names
        "ct-parser-error ct-parser-error-at ct-parser-expected ct-parser-get-pos " pa @ pn @ l @ add-builtin-names
        "ct-parser-inject ct-parser-last-line ct-parser-peek " pa @ pn @ l @ add-builtin-names
        "ct-parser-register-block-opener ct-parser-remaining ct-parser-restore " pa @ pn @ l @ add-builtin-names
        "ct-parser-session-begin ct-parser-session-commit " pa @ pn @ l @ add-builtin-names
        "ct-parser-session-rollback ct-parser-set-pos ct-parser-set-token-hook " pa @ pn @ l @ add-builtin-names
        "ct-parser-slice ct-parser-tail ct-parser-unregister-block-opener " pa @ pn @ l @ add-builtin-names
        "ct-recovery-get-restore-point ct-recovery-get-retry-limit ct-recovery-jump " pa @ pn @ l @ add-builtin-names
        "ct-recovery-list-restore-points ct-recovery-resume " pa @ pn @ l @ add-builtin-names
        "ct-recovery-set-retry-limit ct-rewrite-add-grammar " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-add-grammar-named ct-rewrite-add-reader " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-add-reader-named ct-rewrite-clear-grammar " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-clear-loop-reports ct-rewrite-clear-reader ct-rewrite-dry-run " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-get-loop-reports ct-rewrite-get-max-steps " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-list-active-pipelines ct-rewrite-list-grammar " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-list-reader ct-rewrite-loop-detection? ct-rewrite-remove " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-rule-get-enabled ct-rewrite-rule-get-guard " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-rule-get-pipeline ct-rewrite-rule-get-priority " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-rule-set-enabled ct-rewrite-rule-set-guard " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-rule-set-pipeline ct-rewrite-rule-set-priority " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-run-on-list ct-rewrite-scope-pop ct-rewrite-scope-push " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-set-loop-detection ct-rewrite-set-max-steps " pa @ pn @ l @ add-builtin-names
        "ct-rewrite-set-pipeline-active ct-rng-int ct-rng-range ct-rng-seed " pa @ pn @ l @ add-builtin-names
        "ct-tokenizer-get-config ct-tokenizer-run ct-tokenizer-set-config " pa @ pn @ l @ add-builtin-names
        "diagnostic-category diagnostic-code diagnostic-message diagnostic-new " pa @ pn @ l @ add-builtin-names
        "diagnostic-phase diagnostic-primary diagnostic-related diagnostic-severity " pa @ pn @ l @ add-builtin-names
        "emit event-name event-new event-payload event-payload-get " pa @ pn @ l @ add-builtin-names
        "event-payload-set event-timestamp expansion-frame-call-site " pa @ pn @ l @ add-builtin-names
        "expansion-frame-definition-origin expansion-frame-kind " pa @ pn @ l @ add-builtin-names
        "expansion-frame-name gensym i identifier? int>string lexeme list-append " pa @ pn @ l @ add-builtin-names
        "list-clear list-clone list-contains? list-deep-clone list-empty? " pa @ pn @ l @ add-builtin-names
        "list-extend list-find list-get list-insert list-last list-length list-new " pa @ pn @ l @ add-builtin-names
        "list-peek-front list-pop list-pop-front list-push-front list-remove " pa @ pn @ l @ add-builtin-names
        "list-reverse list-set list-slice list>syntax map-clear map-clone " pa @ pn @ l @ add-builtin-names
        "map-delete map-empty? map-get map-has? map-keys map-length map-merge " pa @ pn @ l @ add-builtin-names
        "map-new map-set map-values nil nil? repr source-cursor-eof? " pa @ pn @ l @ add-builtin-names
        "source-cursor-new source-cursor-peek source-cursor-pos source-cursor-read " pa @ pn @ l @ add-builtin-names
        "source-cursor-set-pos source-cursor-slice source-cursor-span " pa @ pn @ l @ add-builtin-names
        "source-origin-end source-origin-end-column source-origin-end-line " pa @ pn @ l @ add-builtin-names
        "source-origin-path source-origin-start source-origin-start-column " pa @ pn @ l @ add-builtin-names
        "source-origin-start-line static-assert string-append string-contains? " pa @ pn @ l @ add-builtin-names
        "string-ends-with? string-equal? string-join string-length string-lower " pa @ pn @ l @ add-builtin-names
        "string-replace string-split string-starts-with? string-strip string-upper " pa @ pn @ l @ add-builtin-names
        "string-utf8-length syntax-concat syntax-get syntax-length syntax-slice " pa @ pn @ l @ add-builtin-names
        "syntax>list token-column token-expansion-chain token-from-origin " pa @ pn @ l @ add-builtin-names
        "token-lexeme token-line token-origin token-slice token-with-lexeme token? " pa @ pn @ l @ add-builtin-names
        "try-string>int " pa @ pn @ l @ add-builtin-names
    end
end

# addr n prefix-addr prefix-n list --: the names in the text (a space after
# each) that start with the prefix and no definition has, into the list
word add-builtin-names
    with ta tn pa pn l in
        0
        with i in
            while i @ tn @ < do
                i @
                with j in
                    while ta @ j @ + c@ 32 != do
                        j j @ 1 + !
                    end
                    ta @ i @ + j @ i @ -
                    with na nn in
                        na @ nn @ pa @ pn @ starts-with? if
                            na @ nn @ defined-name? not if
                                l @ na @ nn @ ct-str sorted-insert
                            end
                        end
                    end
                    i j @ 1 + !
                end
            end
        end
    end
end

# addr n -- flag: a definition in force has the name
word defined-name?
    with a n in
        nwords @ for
            nwords @ r@ - 128 * dict +
            dup 80 + @ if
                dup @ swap 8 + @ a @ n @ s= if
                    1 ret
                end
            else
                drop
            end
        end
        0
    end
end

# prefix --: the names defined that start with it, sorted
word b-def-names
    cpop-text list-make 0
    with pa pn l i in
        while i @ nwords @ < do
            i @ 128 * dict +
            with e in
                e @ 80 + @ if
                    e @ @ e @ 8 + @ pa @ pn @ starts-with? if
                        l @ e @ @ e @ 8 + @ ct-str sorted-insert
                    end
                end
            end
            i i @ 1 + !
        end
        pa @ pn @ l @ add-builtins
        2 l @ cpush
    end
end

word b-def-exists
    cpop-text
    with a n in
        a @ n @ find-name 0 != a @ n @ ct-builtin-id 0 != or a @ n @ pack-owned? or
        a @ n @ "CT" s= or cpush-int
    end
end

# addr n -- flag: a definition of the name a pack owns (seen or not)
word pack-owned?
    over over bucket @
    with a n e in
        while e @ 0 != do
            e @ @ e @ 8 + @ a @ n @ s= e @ own-of @ 0 > and if
                1 ret
            end
            e e @ 64 + @ !
        end
        0
    end
end

# entry -- flag: a macro (of a quotation or of code)
word macro-entry?
    with e in
        e @ 32 + @ 5 == if
            1 ret
        end
        e @ 32 + @ 6 == e @ 112 + @ 2 band 0 != and
    end
end

# entry -- list: a macro's parameters' names
word macro-param-list
    56 + @ list-make 0
    with pb l i in
        while i @ pb @ @ < do
            l @ 1 pb @ 8 + i @ 16 * + dup @ swap 8 + @ ct-str list-push
            i i @ 1 + !
        end
        l @
    end
end

# -- (the input's state, to put back with lex-leave)
word lex-state
    cur @ src-end @ lineno @ mdepth @ mfloor @ tok @ tok-len @ tok-line @
end

# rec --: the input made a record's text (its start, end and line), read
# on its own
word lex-record
    with r in
        cur r @ @ ! src-end r @ 8 + @ ! lineno r @ 16 + @ ! mfloor mdepth @ !
    end
end

# (the input's state saved) --
word lex-leave
    with c e l d mf t n tl in
        cur c @ ! src-end e @ ! lineno l @ ! mdepth d @ ! mfloor mf @ !
        tok t @ ! tok-len n @ ! tok-line tl @ !
    end
end

# entry -- rec: a macro's body text, up to its ;
word macro-body-text
    104 + @ lex-state
    with r c e l d mf t n tl in
        r @ lex-record
        r @ @
        begin
            token
            tok-len @ 0 == if
                break
            end
            ";" tok= if
                break
            end
            "\\" tok= if
                token
            end
        again
        tok-len @ 0 == if
            src-end @
        else
            tok @
        end
        over - ct-str
        c @ e @ l @ d @ mf @ t @ n @ tl @ lex-leave
    end
end

# map addr n -- kind payload flag: the value of the map's string key
word map-lookup
    ct-str 1 swap
    with m kk kp in
        m @ kk @ kp @ map-find
        dup 0 < if
            drop 7 0 0 ret
        end
        m @ 8 + @ swap list-at val@ 1
    end
end

word b-macro-get
    cpop-target
    with e in
        e @ 0 == if
            7 0 cpush 0 cpush-int ret
        end
        e @ macro-entry? not if
            7 0 cpush 0 cpush-int ret
        end
        map-make
        with m in
            m @ 1 "parameters" ct-str 2 e @ macro-param-list map-put
            m @ 1 "body" ct-str 4 e @ macro-body-text map-put
            m @ 1 "metadata" ct-str
            e @ 120 + @ dup 0 == if
                drop map-make
            end
            8 swap deep-copy map-put
            8 m @ cpush 1 cpush-int
        end
    end
end

# entry list rec --: the macro made again, of these parameters and body
word macro-redefine
    with e pl body in
        pl @ @ 16 * 8 + ct-alloc
        with pb in
            pb @ pl @ @ !
            0
            with i in
                while i @ pl @ @ < do
                    pl @ i @ list-at val@ swap 1 != if
                        "ct-macro-set-by-name: a parameter that is not a string" fail-tok
                    end
                    str-text pb @ 8 + i @ 16 * + rot rot val!
                    i i @ 1 + !
                end
            end
            ct-tb-n @
            with s in
                body @ str-text tb-append
                " ;" tb-append
                s @ tb-take
            end
            lex-state
            with text c en l d mf t n tl in
                cur text @ 8 + !
                src-end text @ 8 + text @ @ + !
                mfloor mdepth @ !
                token
                e @ pb @ macro-body
                c @ en @ l @ d @ mf @ t @ n @ tl @ lex-leave
            end
        end
    end
end

word b-macro-set
    8 cpop-kind swap cpop-target
    with pm e in
        e @ 0 == if
            0 cpush-int ret
        end
        e @ macro-entry? not if
            0 cpush-int ret
        end
        pm @ "metadata" map-lookup if
            over 8 != if
                "ct-macro-set-by-name: the metadata is not a map" fail-tok
            end
            over over handle-kind-in dup if
                ct-tb-n @
                with hk s in
                    "[definition-argument-invalid] ct-macro-set-by-name: metadata cannot hold a " tb-append
                    hk @ 9 == if "RewriteHandle" else hk @ 10 == if "TokenHookHandle" else "DefinitionHandle" end
                    tb-append
                    s @ tb-take str-text fail-tok
                end
            end
            drop
            deep-copy nip e @ 120 + swap !
        else
            drop drop
        end
        pm @ "parameters" map-lookup
        pm @ "body" map-lookup
        with pk pp hp bk bp hb in
            hp @ hb @ or if
                hp @ pk @ 2 != and if
                    "ct-macro-set-by-name: the parameters are not a list" fail-tok
                end
                hb @ bk @ 4 != and if
                    "ct-macro-set-by-name: the body is not Syntax" fail-tok
                end
                e @
                hp @ if
                    pp @
                else
                    e @ macro-param-list
                end
                hb @ if
                    bp @
                else
                    e @ macro-body-text
                end
                macro-redefine
            end
        end
        1 cpush-int
    end
end

# name body --: a word's body set: its compile-time code now, and a new
# definition of it (of its priority) read next
word b-set-body
    cpop-syntax swap cpop-target
    with body e in
        e @ 0 == if
            0 cpush-int ret
        end
        e @ macro-entry? if
            e @ e @ macro-param-list body @ macro-redefine
            1 cpush-int ret
        end
        ct-tb-n @
        with s in
            body @ str-text tb-append
            " end" tb-append
            s @ tb-take
        end
        with t in
            e @ t @ 8 + tok-line @ ct-record-at
            e @ 104 + @ 8 + t @ 8 + t @ @ + !
        end
        e @ 32 + @ 6 != if
            e @ 112 + dup @ 0x10000 bor !
            ct-tb-n @
            with s in
                "priority " tb-append e @ 72 + @ tb-dec
                e @ 32 + @ 2 == if
                    " inline" tb-append
                end
                " word " tb-append e @ @ e @ 8 + @ tb-append 32 tb-byte
                body @ str-text tb-append " end\n" tb-append
                ct-tb s @ + ct-pend ct-pend-n @ + ct-tb-n @ s @ - copy-bytes
                ct-pend-n ct-pend-n @ ct-tb-n @ s @ - + !
                ct-tb-n s @ !
            end
        end
        1 cpush-int
    end
end

word b-prefer-l2
    cpop-target
    dup 0 == if
        cpush-int ret
    end
    112 + dup @ 8 bor !
    1 cpush-int
end

word b-asm-by-name
    cpop-target
    with e in
        e @ 0 != if
            e @ 112 + @ 16 band if
                1 e @ 120 + @ cpush 1 cpush-int ret
            end
        end
        7 0 cpush 0 cpush-int
    end
end

# list name-addr name-n kind payload --
word op-push
    with l a n k v in
        map-make
        with m in
            m @ 1 "op" ct-str 1 a @ n @ ct-str map-put
            m @ 1 "data" ct-str k @ v @ map-put
            l @ 8 m @ list-push
        end
    end
end

# -- flag: a token a body's operations here do not show (control flow, a
# binding, a const or a macro: l2c's operations for them differ)
word body-op-unknown?
    tok @ tok-len @
    match
        ["if"] => 1 ["else"] => 1 ["while"] => 1 ["do"] => 1 ["for"] => 1
        ["begin"] => 1 ["again"] => 1 ["break"] => 1 ["continue"] => 1 ["with"] => 1
        ["in"] => 1 ["match"] => 1 ["label"] => 1 ["goto"] => 1 ["["] => 1 ["]"] => 1
        ["{"] => 1 ["}"] => 1 ["end"] => 1
        [_] => 0
    end
    dup if
        ret
    end
    drop
    tok @ c@ '$' == if
        1 ret
    end
    find-word
    dup 0 == if
        ret
    end
    dup 32 + @ 1 == swap macro-entry? or
end

# The body's operations: a map of op and data each (for straight bodies)
word b-body-by-name
    cpop-target
    with e in
        e @ 0 == if
            7 0 cpush 0 cpush-int ret
        end
        e @ 104 + @ 0 == if
            7 0 cpush 0 cpush-int ret
        end
        e @ 104 + @ lex-state list-make
        with r c en l d mf t n tl ops in
            r @ lex-record
            begin
                token
                tok-len @ 0 == if
                    break
                end
                r @ 48 + @ 7 == ";" tok= and if
                    break
                end
                r @ 48 + @ 0 == "end" tok= and if
                    break
                end
                "\\" tok= if
                    "ct-definition-body-by-name: this body is not taken" fail-tok
                end
                tok @ c@ '"' == if
                    ops @ "literal" 1 decode-string ct-str op-push continue
                end
                tok @ c@ '\'' == if
                    ops @ "literal" 0 char-value op-push continue
                end
                tok @ c@ '`' == if
                    ops @ "syntax" 7 0 op-push continue
                end
                "ret" tok= if
                    ops @ "ret" 7 0 op-push continue
                end
                tok @ c@ '&' == tok-len @ 1 > and if
                    ops @ "word_ptr" 1 tok @ 1 + tok-len @ 1 - ct-str op-push continue
                end
                parse-number if
                    with v in
                        ops @ "literal" 0 v @ op-push
                    end
                    continue
                end
                drop
                parse-float if
                    drop ops @ "literal" 7 0 op-push continue
                end
                drop
                body-op-unknown? if
                    "ct-definition-body-by-name: control flow, bindings, consts and macros are not taken"
                    fail-tok
                end
                ops @ "word" 1 tok @ tok-len @ ct-str op-push
            again
            c @ en @ l @ d @ mf @ t @ n @ tl @ lex-leave
            2 ops @ cpush 1 cpush-int
        end
    end
end

# arg --: a word that has a built-in of its name: the one l2c would run now
word ct-call-or-builtin
    dup 32 shr 0xffff band over 48 shr rot 0xffffffff band
    with id loc e in
        id @ e @ prefer-def? if
            e @ ct-call
        else
            id @ loc @ builtin-at
        end
    end
end

# id loc --: the built-in run, called from compiled code at the place loc
# (ct-locs; 0: none): a frame of the compile-time stack while it runs
word builtin-at
    ct-op-loc @
    with id loc ol in
        ct-op-loc loc @ !
        bi-depth ct-sp @ ct-floor @ - 16 / !
        cs-n @ 8 * ct-cstack + loc @ 0x4000000000000000 bor !
        cs-n cs-n @ 1 + !
        id @ ct-builtin
        cs-n cs-n @ 1 - !
        ct-op-loc ol @ !
    end
end

word b-rpick
    cpop-int 1 + 16 * ct-rp @ swap -
    dup ct-rstack < if
        "rpick: an index past the return stack" fail-tok
    end
    cpush-at
end

word b-rswap
    rpop rpop
    with bk bp ak ap in
        bk @ bp @ rpush ak @ ap @ rpush
    end
end


# tokens and Syntax

word b-token-with-lexeme
    1 cpop-kind 3 cpop-kind
    with s t in
        56 ct-alloc
        dup t @ swap 56 copy-bytes
        dup s @ !
        3 swap cpush
    end
end

word b-list-syntax
    2 cpop-kind ct-tb-n @
    with l s in
        l @ @ for
            l @ l @ @ r@ - list-at val@
            over 3 != if
                "list>syntax: a value that is not a token" fail-tok
            end
            ct-render
            r@ 1 > if
                32 tb-byte
            end
        end
        4 s @ tb-take cpush
    end
end

# -- rec: Syntax (or a token, as Syntax)
word cpop-syntax
    cpop swap
    with v k in
        k @ 4 == if
            v @ ret
        end
        k @ 3 == if
            v @ @ ret
        end
        k @ v @ 4 ct-kind-error 0
    end
end

word b-syntax-concat
    cpop-syntax cpop-syntax ct-tb-n @
    with b a s in
        a @ str-text tb-append 32 tb-byte b @ str-text tb-append
        4 s @ tb-take cpush
    end
end

# source cursors

word b-cursor-new
    1 cpop-kind 1 cpop-kind
    with path text in
        32 ct-alloc
        dup text @ !
        dup 8 + 0 !
        dup 16 + 0 !
        dup 24 + path @ !
        5 swap cpush
    end
end

# cursor --: one code point on
word cursor-step
    dup 8 + over 8 + @ 1 + !
    dup 16 + @ over @ 8 + + utf8-len
    over 16 + @ + over @ @ min
    swap 16 + swap !
end

word b-cursor-read
    5 cpop-kind
    dup cursor-cp
    with c cp in
        c @ cursor-step
        5 c @ cpush cp @ cpush-int
    end
end

word b-cursor-slice
    cpop-int cpop-int 5 cpop-kind
    with e s c in
        s @ 0 < s @ e @ > or if
            "source-cursor-slice: a bad range" fail-tok
        end
        c @ @ str-text
        with a n in
            a @ n @ s @ cp-offset
            a @ n @ e @ cp-offset
            with from to in
                1 a @ from @ + to @ from @ - ct-str cpush
            end
        end
    end
end

word b-cursor-set-pos
    cpop-int 5 cpop-kind
    with i c in
        c @ 8 + i @ !
        c @ 16 + c @ @ str-text i @ cp-offset !
        5 c @ cpush
    end
end

# the parser

word b-consume
    flush-direct
    token
    tok-len @ 0 == if
        "ct-parser-consume: the end of the input" fail
    end
    3 tok-value cpush
end

# base count-addr addr n --: a list of lines, the output's data, bss or
# text preamble
word ct-output-lines
    with b na wa wn in
        2 cpop-kind 0
        with l i in
            while i @ l @ @ < do
                l @ i @ list-at @ 1 != if
                    ct-tb-n @
                    with s in
                        wa @ wn @ tb-append ": expected a list of strings" tb-append
                        s @ tb-take str-text rw-error
                    end
                end
                i i @ 1 + !
            end
            i 0 !
            while i @ l @ @ < do
                1 l @ i @ list-at 8 + @ cpush
                b @ na @ ct-output-line
                i i @ 1 + !
            end
        end
    end
end

# list -- syntax: the tokens' Syntax
word tokens-syntax
    2 swap cpush b-list-syntax cpop nip
end

# syntax-get [*, syntax | index] -> [* | token]
word b-syntax-get
    cpop-int cpop-syntax syntax-tokens
    with i l in
        i @ 0 < if
            i i @ l @ @ + !
        end
        i @ 0 < i @ l @ @ >= or if
            "syntax-get: index out of range" fail-tok
        end
        l @ i @ list-at val@ cpush
    end
end

# syntax-slice [*, syntax, start | end] -> [* | syntax]
word b-syntax-slice
    cpop-int cpop-int cpop-syntax syntax-tokens list-make
    with e st l out in
        st @ l @ @ slice-bound
        with i in
            while i @ e @ l @ @ slice-bound < do
                out @ l @ i @ list-at val@ list-push
                i i @ 1 + !
            end
        end
        out @ tokens-syntax 4 swap cpush
    end
end

# kind payload -- addr n: a string's or token's text
word lexeme-of
    with k v in
        k @ 1 == if
            v @ str-text ret
        end
        k @ 3 == if
            v @ @ str-text ret
        end
        "ct-parser-expected expects a string, token, or list of them" fail-tok
        0 0
    end
end

# ct-parser-expected [* | expected] -> [*, token | found]: the next token,
# when it is one of those (it is not read)
word b-expected
    flush-direct
    cpop
    with k v in
        k @ 2 == if
            v @ @ 0 == if
                "ct-parser-expected: expected list must not be empty" fail-tok
            end
            v @
        else
            list-make dup k @ v @ list-push
        end
        lex-state
        with l c e ln d mf t n tl in
            token
            tok-len @ 0 != if
                0
                with i in
                    while i @ l @ @ < do
                        l @ i @ list-at val@ lexeme-of tok @ tok-len @ s= if
                            3 tok-value
                            c @ e @ ln @ d @ mf @ t @ n @ tl @ lex-leave
                            cpush 1 cpush-int ret
                        end
                        i i @ 1 + !
                    end
                end
            end
            c @ e @ ln @ d @ mf @ t @ n @ tl @ lex-leave
            7 0 cpush 0 cpush-int
        end
    end
end

# ct-parser-collect-until [* | delimiter] -> [*, tokens | found]
word b-collect-until
    flush-direct
    cpop-text list-make 0
    with da dn l found in
        dn @ 0 == if
            "ct-parser-collect-until: delimiter must not be empty" fail-tok
        end
        begin
            token
            tok-len @ 0 == if
                break
            end
            tok @ tok-len @ da @ dn @ s= if
                found 1 ! break
            end
            l @ 3 tok-value list-push
        again
        2 l @ cpush found @ cpush-int
    end
end

# ct-parser-collect-balanced [*, open | close] -> [*, tokens | found]
word b-collect-balanced
    flush-direct
    cpop-text cpop-text list-make 0 0
    with ca cn oa on l depth found in
        on @ 0 == cn @ 0 == or if
            "ct-parser-collect-balanced: delimiter must not be empty" fail-tok
        end
        begin
            token
            tok-len @ 0 == if
                break
            end
            tok @ tok-len @ ca @ cn @ s= if
                depth @ 0 == if
                    found 1 ! break
                end
                depth depth @ 1 - !
            else
                oa @ on @ ca @ cn @ s= not tok @ tok-len @ oa @ on @ s= and if
                    depth depth @ 1 + !
                end
            end
            l @ 3 tok-value list-push
        again
        2 l @ cpush found @ cpush-int
    end
end

# base count-addr --: a line of the output's data or bss
word ct-output-line
    with b na in
        cpop-text
        with a n in
            a @ b @ na @ @ + n @ copy-bytes
            b @ na @ @ + n @ + '\n' c!
            na @ na @ @ n @ + 1 + !
        end
    end
end

word b-emit
    ct-tb-n @
    with s in
        cpop ct-render
        ct-tb s @ + ct-eb ct-eb-n @ + ct-tb-n @ s @ - copy-bytes
        ct-eb-n ct-eb-n @ ct-tb-n @ s @ - + !
        ct-eb ct-eb-n @ + '\n' c!
        ct-eb-n ct-eb-n @ 1 + !
        ct-tb-n s @ !
    end
end

word b-gensym
    cpop-text ct-tb-n @
    with a n s in
        a @ n @ tb-append '_' tb-byte
        ct-gensym ct-gensym @ 1 + !
        ct-gensym @ tb-dec
        1 s @ tb-take cpush
    end
end

word b-static-assert
    cpop-int 0 == if
        ct-tb-n @
        with s in
            "static assertion failed" tb-append
            ct-op-loc @ if
                ct-op-loc @ 40 * ct-locs +
                with l in
                    " at " tb-append l @ @ file-abs-path str-text tb-append ":" tb-append
                    l @ 8 + @ tb-dec ":" tb-append l @ 16 + @ tb-dec
                end
            end
            s @ tb-take str-text fail
        end
    end
end

# id --
word ct-builtin
    match
        [1] => 0 cslot cpush-at
        [2] => cpop drop drop
        [3] => b-swap
        [4] => 1 cslot cpush-at
        [5] => b-rot
        [6] => b-unrot
        [7] => b-swap cpop drop drop
        [8] => b-tuck
        [9] => 1 cslot cpush-at 1 cslot cpush-at
        [10] => cpop drop drop cpop drop drop
        [11] => cpop-int cslot cpush-at
        [12] => cpop rpush
        [13] => rpop cpush
        [14] => ct-rp @ 16 - cpush-at
        [15] => rpop drop drop
        [16] => b-rpick
        [17] => b-rswap
        [20] => cpop-ints + cpush-int
        [21] => cpop-ints swap - cpush-int
        [22] => cpop-ints * cpush-int
        [23] => b-div swap / cpush-int
        [24] => b-div swap % cpush-int
        [25] => b-eq
        [26] => b-eq cpop-int not cpush-int
        [27] => cpop-ints > cpush-int
        [28] => cpop-ints < cpush-int
        [29] => cpop-ints >= cpush-int
        [30] => cpop-ints <= cpush-int
        [31] => cpop-flag cpop-flag and cpush-int
        [32] => cpop-flag cpop-flag or cpush-int
        [33] => cpop-flag not cpush-int
        [34] => cpop-ints band cpush-int
        [35] => cpop-ints bor cpush-int
        [36] => cpop-ints swap shl cpush-int
        [37] => cpop-ints swap shr cpush-int
        [38] => cpop-int 0 swap - cpush-int
        [39] => cpop-int dup 0 < if 0 swap - end cpush-int
        [40] => cpop-ints min cpush-int
        [41] => cpop-ints max cpush-int
        [42] => b-fetch
        [43] => b-store
        [50] => b-string-append
        [51] => cpop-text cp-count cpush-int
        [52] => cpop-text cpop-text s= cpush-int
        [53] => b-string-split
        [54] => b-starts-with
        [55] => b-ends-with
        [56] => b-contains
        [57] => b-int-string
        [58] => b-try-int
        [59] => b-identifier
        [60] => b-string-join
        [61] => b-string-strip
        [62] => 0 b-string-case
        [63] => 1 b-string-case
        [64] => 1 cpop-kind @ cpush-int
        [65] => b-string-replace
        [66] => b-lexeme
        [70] => b-list-new
        [71] => b-list-append
        [72] => b-list-get
        [73] => b-list-set
        [74] => 2 cpop-kind @ cpush-int
        [75] => 2 cpop-kind @ 0 == cpush-int
        [76] => 2 cpop-kind 0 list-take
        [77] => 2 cpop-kind 1 list-take
        [78] => 2 cpop-kind 0 list-at cpush-at
        [79] => b-list-push-front
        [80] => 2 cpop-kind dup @ 1 - list-at cpush-at
        [81] => 2 cpop-kind dup 0 ! 2 swap cpush
        [82] => b-list-reverse
        [83] => b-list-clone
        [84] => b-list-extend
        [85] => cpop 2 cpop-kind rot rot list-index 0 >= cpush-int
        [86] => b-list-find
        [87] => b-list-insert
        [88] => b-list-remove
        [89] => b-list-slice
        [99] => 2 cpop-kind list-deep 2 swap cpush
        [90] => 1 3 cpop-kind @ cpush
        [91] => b-token-with-lexeme
        [92] => 3 cpop-kind 8 + @ cpush-int
        [93] => cpop drop 3 == cpush-int
        [94] => b-list-syntax
        [95] => 2 cpop-syntax syntax-tokens cpush
        [96] => b-syntax-concat
        [97] => cpop-syntax syntax-tokens @ cpush-int
        [98] => 3 cpop-kind 24 + @ cpush-int
        [100] => b-cursor-new
        [101] => 5 cpop-kind cursor-cp cpush-int
        [102] => 5 cpop-kind cursor-eof? cpush-int
        [103] => b-cursor-read
        [104] => 5 cpop-kind 8 + @ cpush-int
        [105] => b-cursor-slice
        [106] => b-cursor-set-pos
        [110] => b-consume
        [111] => b-peek
        [112] => flush-direct peek-token nip 0 == cpush-int
        [113] => ct-data ct-data-n ct-output-line
        [114] => ct-bss ct-bss-n ct-output-line
        [115] => b-emit
        [116] => 3 tok-value cpush
        [117] => b-inject
        [118] =>
            cpop-text
            raised-note
            dg-col dsp @ col-of ! dg-len dsp-len @ ! dg-line dsp-line @ !
            ct-tb-n @
            with a n s in
                "[ct-parser-error-raised] " tb-append a @ n @ tb-append
                s @ tb-take str-text 0 0 dsp-file @ dsp-line @ fail-at
            end
        [120] => 7 0 cpush
        [121] => cpop drop 7 == cpush-int
        [122] => b-gensym
        [123] => b-static-assert
        [130] => 8 map-make cpush
        [131] => b-map-set
        [132] => b-map-get
        [133] => b-map-has
        [134] => 8 cpop-kind @ @ cpush-int
        [135] => 8 cpop-kind @ @ 0 == cpush-int
        [136] => 8 cpop-kind dup @ 0 ! dup 8 + @ 0 ! 8 swap cpush
        [137] => 2 8 cpop-kind @ list-copy cpush
        [138] => 2 8 cpop-kind 8 + @ list-copy cpush
        [139] => b-map-clone
        [140] => b-map-delete
        [141] => b-map-merge
        [150] => b-def-exists
        [151] => 1 0 0 ct-str cpush b-def-names
        [152] => b-def-names
        [153] => 0 b-macro-get
        [154] => 0 b-macro-set
        [155] => 0 b-set-body
        [156] => 0 b-prefer-l2
        [157] => 0 b-asm-by-name
        [158] => 0 b-body-by-name
        [160] => b-frame-new
        [161] => b-control-set
        [162] => 1 b-control-get
        [163] => 0 b-control-get
        [164] => b-add-close-op
        [165] => 8 cpop-kind frame-push
        [166] => 8 frame-pop cpush
        [167] => frame-peek cpush
        [168] => frame-depth cpush-int
        [169] => b-label-new
        [170] => b-op-emit
        [171] => b-block-opener
        [172] => 1 b-override
        [173] => 0 b-override
        [174] => tok-line @ cpush-int
        [180] => 0 0 b-rw-add
        [181] => 0 1 b-rw-add
        [182] => 1 0 b-rw-add
        [183] => 1 1 b-rw-add
        [184] => b-rw-remove
        [185] => 0 b-rw-clear
        [186] => 1 b-rw-clear
        [187] => 0 b-rw-list
        [188] => 1 b-rw-list
        [189] => rw-init rw-loopdet cpop-int 0 != !
        [190] => rw-init rw-loopdet @ cpush-int
        [191] => 2 list-make cpush
        [192] => 0 cpush-int
        [193] => b-rw-max-steps
        [194] => rw-init rw-max @ cpush-int
        [195] => b-rw-set-pipeline
        [196] => b-rw-pipelines
        [197] => b-rw-scope-push
        [198] => b-rw-scope-pop
        [199] => 0 b-rw-run
        [200] => 1 b-rw-run
        [201] => "priority" b-rw-set
        [202] => "enabled" b-rw-set
        [203] => "pipeline" b-rw-set
        [204] => "guard" b-rw-set
        [205] => "priority" b-rw-get
        [206] => "enabled" b-rw-get
        [207] => "pipeline" b-rw-get
        [208] => "guard" b-rw-get
        [209] => 0 b-unregister
        [210] => b-remaining
        [211] => exp-limit @ dup 0 == if drop 256 end cpush-int
        [212] => b-exp-limit
        [213] => b-lang-create
        [214] => "ct-lang-exists?" "pack name" cpop-pack-name lang-find 0 != cpush-int
        [215] => "ct-lang-activate" 1 b-lang-set-active
        [216] => "ct-lang-deactivate" 0 b-lang-set-active
        [217] => b-lang-status
        [218] => "ct-lang-register-macro" 1 b-lang-adopt
        [219] => "ct-lang-register-word" 0 b-lang-adopt
        [220] => b-hook-add
        [221] => b-hook-remove
        [222] => 1 1 1 b-rw-add-own
        [223] => 0 1 1 b-rw-add-own
        [224] => 0 b-lang-list
        [225] => 1 b-lang-list
        [226] => b-lang-set-meta
        [227] => b-lang-get-meta
        [228] => "priority" b-hook-set
        [229] => "enabled" b-hook-set
        [230] => b-res-set-priority
        [231] => b-res-get-priority
        [232] => b-res-unregister
        [233] => b-lang-remove
        [234] => "ct-lang-active?" "pack name" cpop-pack-name lang-find dup if pack-active? end cpush-int
        [235] => b-set-token-hook
        [236] => rw-changed tok-hook 0 !
        [237] => ct-pre ct-pre-n "ct-output-append-text-preamble" ct-output-lines
        [238] => out-gen out-gen @ 1 + ! ct-pre-n 0 ! ct-pre ct-pre-n "ct-output-set-text-preamble" ct-output-lines
        [239] => out-gen out-gen @ 1 + ! ct-pre-n 0 !
        [240] => out-gen out-gen @ 1 + ! ct-data-n 0 ! ct-data ct-data-n "ct-output-set-data" ct-output-lines
        [241] => out-gen out-gen @ 1 + ! ct-data-n 0 !
        [242] => out-gen out-gen @ 1 + ! ct-bss-n 0 ! bss-set 1 ! ct-bss ct-bss-n "ct-output-set-bss" ct-output-lines
        [243] => out-gen out-gen @ 1 + ! ct-bss-n 0 ! bss-set 1 !
        [244] => b-syntax-get
        [245] => b-syntax-slice
        [246] => b-collect-until
        [247] => b-collect-balanced
        [248] => b-expected
        [249] => b-event-new
        [250] => "event-name" cpop-event "event" map-lookup drop cpush
        [251] => "event-payload" cpop-event "payload" map-lookup drop cpush
        [252] => b-event-payload-get
        [253] => b-event-payload-set
        [254] => "event-timestamp" cpop-event "timestamp_ns" map-lookup cpush-int-after
        [255] => b-event-subscribe
        [256] => b-event-unsubscribe
        [257] => b-event-emit
        [258] => b-event-emit-object
        [259] => events-off @ not cpush-int
        [260] => cpop-int events-off @ not cpush-int 0 == events-off swap !
        [261] => 0 cpush-int
        [262] => cpop drop drop 0 cpush-int
        [263] => b-repr
        [264] => b-get-pos
        [265] => b-set-pos
        [266] =>
            cpop swap dup 0 != if
                ct-tb-n @
                with v k s in
                    "[ct-argument-type] ct-rng-seed: seed must be an integer, got " tb-append k @ kind-text tb-append
                    s @ tb-take str-text fail
                end
            end
            drop rng-seed
        [267] => b-rng-int
        [268] => b-rng-range
        [269] => 0 b-clone
        [270] => 0 b-rename
        [271] => b-predeclare
        [272] => b-rec-list [273] => b-rec-get [274] => b-rec-jump [275] => b-rec-resume
        [276] => b-rec-get-limit [277] => b-rec-set-limit
        [278] => "severity" b-diag-field [279] => "code" b-diag-field
        [280] => "category" b-diag-field [281] => "phase" b-diag-field
        [282] => "message" b-diag-field [283] => "primary" b-diag-field
        [284] => "related" b-diag-field [285] => b-register-source
        [286] => "ct-diagnostic-error" cpop-string-for str-text fail
        [287] => "ct-diagnostic-error-at" b-error-at [288] => "ct-parser-error-at" b-error-at
        [289] => b-diag-warning [290] => b-diag-note [291] => b-diag-list
        [292] => b-diag-raise [293] => b-diag-new [294] => b-loop-index
        [295] => b-token-origin [296] => b-token-from-origin [297] => b-token-slice
        [298] => b-token-chain
        [299] => "path" "source-origin-path" b-origin-field
        [300] => "start" "source-origin-start" b-origin-field
        [301] => "end" "source-origin-end" b-origin-field
        [302] => "start_line" "source-origin-start-line" b-origin-field
        [303] => "start_column" "source-origin-start-column" b-origin-field
        [304] => "end_line" "source-origin-end-line" b-origin-field
        [305] => "end_column" "source-origin-end-column" b-origin-field
        [306] => "kind" "expansion-frame-kind" b-frame-field
        [307] => "name" "expansion-frame-name" b-frame-field
        [308] => "call-site" "expansion-frame-call-site" b-frame-field
        [309] => "definition-origin" "expansion-frame-definition-origin" b-frame-field
        [310] => b-cursor-span
        [311] => 1 b-macro-get [312] => 1 b-macro-set [313] => 1 b-set-body
        [314] => 1 b-prefer-l2 [315] => 1 b-asm-by-name [316] => 1 b-body-by-name
        [317] => 1 b-clone [318] => 1 b-rename [319] => 1 b-unregister
        [320] => 1 b-def-get [321] => 0 b-def-get [322] => 1 b-def-source [323] => 0 b-def-source
        [324] => "ct-definition-set-priority" 1 b-def-set-priority
        [325] => "ct-definition-set-priority-by-name" 0 b-def-set-priority
        [326] => "ct-definition-set-flags" 1 b-def-set-flags
        [327] => "ct-definition-set-flags-by-name" 0 b-def-set-flags
        [328] => "ct-definition-set-asm" 1 b-def-set-asm
        [329] => "ct-definition-set-asm-by-name" 0 b-def-set-asm
        [330] => b-def-candidates [331] => b-def-effect [332] => b-def-set-effect
        [333] => b-checkpoint [334] => b-restore [335] => b-session-begin
        [336] => b-session-commit [337] => b-session-rollback [338] => b-parser-slice
        [339] => b-parser-tail [340] => b-unregister-opener [341] => b-macro-context
        [342] => b-tokenizer-get-config [343] => b-tokenizer-set-config
        [344] => b-tokenizer-run [345] => b-meta-source
        [_] => "compile-time code: an unknown built-in" fail-tok
    end
end

# entry --: a compile-time word met by the parser: a macro of code
# expanded, an immediate word run
word ct-use
    with e in
        e @ 112 + @ 2 band if
            e @ ct-expand-macro ret
        end
        e @ 112 + @ 1 band if
            e @ 0 ct-invoke ret
        end
        in-rword @ if
            ct-taint @ not if
                taint-name tok @ ! taint-len tok-len @ !
                taint-file file @ ! taint-line tok-line @ ! taint-col tok-column !
            end
            ct-taint 1 !
            ret
        end
        "a compile-only word used outside compile-time code" fail-tok
    end
end

# (at compile-time NAME, at the top level) --: when NAME is the word just
# defined and it uses words the program does not have (compile-time
# words, as static-assert), it is taken out of the program: it runs in the
# compiler only (l2c emits only the words main reaches)
word ct-only-last
    last-entry @ 0 == if
        ret
    end
    peek-token find-name last-entry @ != if
        ret
    end
    0
    nrefs @ last-nrefs @ - for
        nrefs @ r@ - refs entry
        dup @ swap 8 + @ find-name 0 == if
            drop 1
        end
    end
    if
        on last-on @ !
        nrefs last-nrefs @ !
        pushed -1 !
        last-entry @ 32 + 6 !
        last-entry @ 88 + -1 !
        last-entry @ 112 + 4 !
    end
end

# in-def -- entry: compile-time NAME: the word run now (in a definition,
# where it is called at run time too, not a compile-only one)
word compile-time-now
    token
    find-word
    dup 0 == if
        ct-tb-n @
        with s in
            "[ct-word-unavailable] unknown word '" tb-append tok @ tok-len @ tb-append "' for compile-time" tb-append
            s @ tb-take str-text fail-at-dsp
        end
    end
    swap if
        dup 32 + @ 6 == over 112 + @ 1 band 0 == and if
            ct-tb-n @
            with s in
                "[ct-word-unavailable] word '" tb-append tok @ tok-len @ tb-append "' is compile-time only" tb-append
                s @ tb-take str-text fail-tok
            end
        end
    end
    next-direct 1 !
    # (the input is the directive while the word runs, as l2c's)
    tok @ tok-len @ tok-line @
    with e ta tn tl in
        tok dsp @ ! tok-len dsp-len @ ! tok-line dsp-line @ !
        e @ 0 ct-invoke
        tok ta @ ! tok-len tn @ ! tok-line tl @ !
        e @
    end
end

# ---- Definitions and files -------------------------------------------------

word compile-word
    tok @ tok-line @ token
    with wa wl in
        tok-len @ 0 == if
            ct-tb-n @
            with s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append tb-dsp-at
                s @ tb-take str-text fail
            end
        end
        "import" tok= tok-line @ wl @ > and tok @ first-on-line? and if
            ct-tb-n @
            with s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append tb-dsp-at
                " (an import line follows it)" tb-append
                s @ tb-take str-text fail
            end
        end
    end
    kw-addr tok @ !
    wordno nwords @ !
    last-on on @ !
    last-nrefs nrefs @ !
    add-word last-entry over !
    dup "regular" publish-def
    dup ct-record
    # (a word followed by immediate or compile-only runs in the compiler:
    # its body is not compiled into the program)
    ct-word-ahead? if
        32 + 6 !
        last-entry @ 104 + @ 64 + cur @ !
        last-entry @ publish rd-tok 0 !
        last-entry @ 104 + @ ct-eager
        ret
    end
    put-def-label
    last-entry @ checks-enter
    wdepth 0 ! brk -1 ! floor 0 ! lab-n 0 ! lab-floor 0 ! lab-x 0 ! lst-n 0 !
    # (a definition read while another is, by compile-time code: that one
    # is the parser's again after it; the scan of its blocks is a part of
    # its parse)
    cur-def @
    cur-def last-entry @ !
    check-regular
    in-rword 1 ! ct-taint 0 !
    last-entry @ lg-begin
    -1 0 0 block-body expect-end
    last-entry @ swap lg-end
    cur-def swap !
    last-entry @ lab-check
    last-entry @ 104 + @ 64 + cur @ !
    in-rword 0 !
    checks-ret
    "    ret" say
    last-entry @ checks-leave
    # (a word that uses a compile-only word is compile-only too: l2c
    # rejects it only where the program would run it)
    ct-taint @ if
        last-entry @ dict - 128 / 48 * taints +
        with t in
            t @ taint-name @ ! t @ 8 + taint-len @ ! t @ 16 + taint-file @ !
            t @ 24 + taint-line @ ! t @ 32 + taint-col @ ! t @ 40 + 1 !
        end
        on last-on @ !
        nrefs last-nrefs @ !
        pushed -1 !
        last-entry @ 32 + 6 !
        last-entry @ 88 + -1 !
        last-entry @ 112 + 4 !
    end
    last-entry @ publish
end

word compile-const
    token
    tok-len @ 0 == if
        "[definition-const-invalid] 'const' needs a name and a value: const NAME value" fail-dsp
    end
    '.' name? not if
        ct-tb-n @
        with s in
            "[definition-const-invalid] invalid const name '" tb-append tok @ tok-len @ tb-append "'" tb-append
            s @ tb-take str-text fail-dsp
        end
    end
    add-word
    token
    tok-len @ 0 == if
        "[definition-const-invalid] 'const' needs a name and a value: const NAME value" fail-dsp
    end
    with e in
        e @ 32 + 1 !
        e @ 40 + tok @ !
        e @ 48 + tok-len @ !
        # (the value's place: its file, line above bit 40)
        e @ 56 + tok-line @ 40 shl file @ bor !
        e @ publish
    end
end

# The body is compiled here as a word's, for the calls before its
# definition (l2c finds the words after the whole program is read); each
# call after it compiles the body again.
word compile-inline
    token
    tok-len @ 0 == if
        "word without a name" fail
    end
    wordno nwords @ !
    add-word
    dup ct-record
    with e in
        pres @ if
            e @ 112 + e @ 112 + @ 512 bor !
            pres 0 !
        end
        e @ 32 + 2 !
        e @ 40 + cur @ !
        e @ 48 + lineno @ !
        e @ 56 + file @ !
        e @ put-def-label
        wdepth 0 ! brk -1 ! floor 0 ! lab-n 0 ! lab-floor 0 ! lab-x 0 ! lst-n 0 !
        defining e @ !
        cur-def @
        cur-def e @ !
        check-regular
        e @ lg-begin
        -1 0 0 block-body expect-end
        e @ swap lg-end
        cur-def swap !
        e @ lab-check
        e @ 104 + @ 64 + cur @ !
        defining 0 !
        "    ret" say
        e @ publish
    end
end

# addr -- flag: only blanks before it on its line
word first-on-line?
    begin
        dup file @ 40 + @ <= if
            drop 1 ret
        end
        dup 1 - c@
        dup '\n' == over 0 == or if
            2drop 1 ret
        end
        dup ' ' == swap '\t' == or not if
            drop 0 ret
        end
        1 -
    again
end

# --: the token as a label of the definition (of an inline word's
# expansion: one of its own)
word put-user-label
    lab-x @ if
        "LX" type lab-x @ put-dec
    else
        "L" type wordno @ put-dec
    end
    "_" type tok @ tok-len @ put-mangled
end

# goto? --: the token, a label's name or a goto's (a label once in the
# definition)
word lab-note
    with g in
        tok-len @ 0 == if
            g @ if
                "[parser-label-invalid] label name missing after 'goto'" fail
            end
            "[parser-label-invalid] label name missing after 'label'" fail
        end
        tok @ tok-len @ ident-text? not if
            "[parser-label-invalid] invalid label name" fail-tok
        end
        g @ not if
            lab-n @ lab-floor @ - for
                lab-n @ r@ - 32 * labs +
                with l in
                    l @ @ 0 == l @ 8 + @ l @ 16 + @ tok @ tok-len @ s= and if
                        "[parser-label-invalid] duplicate label" fail-tok
                    end
                end
            end
        end
        lab-n @ 32 * labs +
        dup g @ ! dup 8 + tok @ ! dup 16 + tok-len @ ! 24 + tok-line @ !
        lab-n lab-n @ 1 + !
    end
end

# entry --: (fails) a goto of the definition without its label
word lab-check
    with e in
        lab-n @ lab-floor @ - for
            lab-n @ r@ - 32 * labs +
            with g in
                g @ @ 1 == if
                    0
                    lab-n @ lab-floor @ - for
                        lab-n @ r@ - 32 * labs +
                        with l in
                            l @ @ 0 == l @ 8 + @ l @ 16 + @ g @ 8 + @ g @ 16 + @ s= and or
                        end
                    end
                    not if
                        ct-tb-n @
                        with s in
                            "[parser-label-invalid] 'goto " tb-append g @ 8 + @ g @ 16 + @ tb-append
                            "' in '" tb-append e @ @ e @ 8 + @ tb-append "' has no 'label " tb-append
                            g @ 8 + @ g @ 16 + @ tb-append "' in the definition" tb-append
                            s @ tb-take str-text fail-here
                        end
                    end
                end
            end
        end
    end
end

# --: a struct in a definition: read as l2c reads it, then the error of the
# definitions it makes there
word struct-in-def
    peek-token nip 0 == if
        "[parser-struct-invalid] struct name missing after 'struct'" fail
    end
    token
    tok @ tok-len @ tok-line @ tok-column
    with na nn nl nc in
        begin
            token
            tok-len @ 0 == if
                "[parser-struct-invalid] unterminated struct definition (missing 'end')" fail-at-dsp
            end
            "end" tok= if
                break
            end
            "field" tok= not if
                ct-tb-n @
                with s in
                    "[parser-struct-invalid] expected 'field' or 'end' in struct '" tb-append na @ nn @ tb-append
                    "' definition" tb-append
                    s @ tb-take str-text fail
                end
            end
            peek-token nip 0 == if
                "[parser-struct-invalid] field name missing in struct definition" fail
            end
            token
            tok @ tok-len @
            with fa fn in
                peek-token nip 0 == if
                    ct-tb-n @
                    with s in
                        "[parser-struct-invalid] field size missing for '" tb-append fa @ fn @ tb-append "'" tb-append
                        s @ tb-take str-text fail
                    end
                end
            end
            token
            parse-number nip not if
                ct-tb-n @
                with s in
                    "[parser-struct-invalid] invalid field size '" tb-append tok @ tok-len @ tb-append
                    "' in struct '" tb-append na @ nn @ tb-append "'" tb-append
                    s @ tb-take str-text fail
                end
            end
        again
        # (its words' definitions, at its name)
        tok na @ ! tok-len nn @ ! tok-line nl @ !
        dg-col nc @ ! dg-len nn @ ! dg-line nl @ !
        nested-def-error
    end
end

# --: 'word' in a definition: l2c's error
word nested-def-error
    ct-tb-n @ cur-def @
    with s d in
        "[parser-nested-definition] 'word' inside the definition of '" tb-append d @ @ d @ 8 + @ tb-append
        "': nested definitions are not supported" tb-append
        cur-mac-n @ 0 == if
            "; is an 'end' missing before it, to close '" tb-append d @ @ d @ 8 + @ tb-append "'?" tb-append
        end
        s @ tb-take str-text dg-col @ if 0 0 file @ tok-line @ fail-at else fail end
    end
end

# -- flag: a form of the top level read in a definition (as l2c, which
# reads them anywhere): an error, after the form is read as l2c reads it
word body-form?
    "struct" tok= if
        struct-in-def
    end
    "word" tok= if
        peek-token nip 0 == if
            ct-tb-n @
            with s in
                "[parser-definition-name-missing] definition name missing after 'word' at " tb-append tb-tok-at
                s @ tb-take str-text fail
            end
        end
        nested-def-error
    end
    "inline" tok= if
        "[definition-modifier-invalid] 'inline' must be followed by 'word', ':asm', or 'preserve'" fail
    end
    "macro" tok= if
        "[macro-signature-invalid] macro definitions must be top-level forms" fail
    end
    ":py" tok= if
        ct-tb-n @
        with s in
            "[parser-py-invalid] `:py` definitions are not part of L2 at " tb-append tb-tok-at
            ": write the word in L2 (compile-only words, macros and the compile-time API)" tb-append
            s @ tb-take str-text fail
        end
    end
    "callback" tok= ":asm" tok= or if
        tok @ tok-len @ tok-line @ tok-column
        with ta tn tl tc in
            "callback" tok= if compile-callback else compile-asm end
            dg-col tc @ ! dg-len tn @ ! dg-line tl @ !
            ta @ tn @ "callback" s= if
                "[parser-extern-invalid] callback declarations must be top-level forms" 0 0 file @ tl @ fail-at
            end
            "[parser-asm-invalid] asm definitions must be top-level forms" 0 0 file @ tl @ fail-at
        end
    end
    0
end

# addr n addr2 n2 -- flag: the same name, case and _ against - ignored
word effect=
    with a n b m in
        n @ m @ != if
            0 ret
        end
        0
        with i in
            while i @ n @ < do
                a @ i @ + c@ lower-byte dup '_' == if drop '-' end
                b @ i @ + c@ != if
                    0 ret
                end
                i i @ 1 + !
            end
        end
        1
    end
end

# c -- c: lower case
word lower-byte
    dup 'A' >= over 'Z' <= and if
        32 +
    end
end

# --: an :asm word's effect clause, ( effects NAME ... ), read to its ),
# as l2c: string-io (string, strings, strings-io) is the one effect
word asm-effects
    0 0
    with count names in
        begin
            token
            tok-len @ 0 == if
                "[parser-effect-clause-invalid] unterminated effect clause in asm definition" fail
            end
            ")" tok= if
                break
            end
            count @ 0 == if
                tok @ tok-len @ "effect" effect= tok @ tok-len @ "effects" effect= or not if
                    "[parser-effect-clause-invalid] effect clause must start with 'effect' or 'effects'" fail-tok
                end
            else
                "," tok= not if
                    tok @ tok-len @ "string" effect= tok @ tok-len @ "strings" effect= or
                    tok @ tok-len @ "string-io" effect= or tok @ tok-len @ "strings-io" effect= or not if
                        ct-tb-n @
                        with s in
                            "[parser-effect-clause-invalid] unknown effect '" tb-append tok @ tok-len @ tb-append
                            "' at " tb-append tb-tok-at
                            s @ tb-take str-text fail
                        end
                    end
                    names names @ 1 + !
                end
            end
            count count @ 1 + !
        again
        count @ 0 == if
            "[parser-effect-clause-invalid] effect clause must include 'effect' or 'effects'" fail
        end
        names @ 0 == if
            "[parser-effect-clause-invalid] effect clause missing effect names" fail
        end
    end
end

# addr n -- flag: an asm body has code after a line that is just ret
# (comments after ; and blanks aside)
word asm-returns-early?
    0 0
    with a n seen i in
        while i @ n @ < do
            i @
            with j in
                while j @ n @ < if a @ j @ + c@ dup '\n' != swap ';' != and else 0 end do
                    j j @ 1 + !
                end
                a @ i @ + j @ i @ - trim-blanks
                with ca cn in
                    cn @ 0 > if
                        seen @ if
                            1 ret
                        end
                        ca @ cn @ "ret" s= if
                            seen 1 !
                        end
                    end
                end
                while j @ n @ < if a @ j @ + c@ '\n' != else 0 end do
                    j j @ 1 + !
                end
                i j @ 1 + !
            end
        end
        0
    end
end

# addr n -- addr n: without the blanks around it
word trim-blanks
    with a n in
        while n @ 0 > if a @ c@ 32 <= else 0 end do
            a a @ 1 + ! n n @ 1 - !
        end
        while n @ 0 > if a @ n @ + 1 - c@ 32 <= else 0 end do
            n n @ 1 - !
        end
        a @ n @
    end
end

word compile-asm
    token add-word dup
    dup "asm" publish-def
    "_start" tok= if
        own-start 1 !
        "global _start" say
        "_start:" say
    end
    dup put-def-label
    # (--leak-check: a label of this definition's own, which its calls use,
    # nothing copied; a later definition of the name does not take it)
    opt-leak @ if
        "LA" type dict - 128 / put-dec ":" say
    else
        drop
    end
    token
    "(" tok= if
        asm-effects
        token
    end
    "{" tok= not if
        "expected {" fail-tok
    end
    made-asm? if
        asm-from-tokens
    else
        cur @
        while more if peek '}' != else 0 end do
            peek ';' == if
                while more if peek '\n' != else 0 end do
                    adv
                end
            else
                adv
            end
        end
        more not if
            "[parser-asm-invalid] missing '}' to terminate asm body" fail
        end
        cur @ over -
        adv
    end
    over over say
    with e a n in
        e @ 120 + a @ n @ ct-str !
        e @ 112 + dup @ 16 bor !
        force-inline @ if
            e @ 112 + dup @ 128 bor !
            a @ n @ asm-returns-early? if
                ct-tb-n @
                with s in
                    "[definition-modifier-invalid] inline :asm '" tb-append e @ @ e @ 8 + @ tb-append
                    "' returns before the end of its body (an inlined copy would run on): remove `inline`" tb-append
                    s @ tb-take str-text fail
                end
            end
        end
        # (--leak-check names the words of call sites: none copied, as l2c)
        force-inline @ a @ n @ inlinable? opt-leak @ not and or if
            e @ 16 + a @ !
            e @ 24 + n @ !
        end
        e @
    end
    token ";" tok= not if
        "expected ;" fail-tok
    end
    "    ret" say
    publish
end

# addr n -- flag: an instruction or directive that starts a line of an
# :asm body made of tokens (or a label)
word asm-starter?
    over over + 1 - c@ ':' == if
        drop drop 1 ret
    end
    match
        ["mov"] => 1 ["movzx"] => 1 ["movsx"] => 1 ["movsxd"] => 1 ["lea"] => 1
        ["push"] => 1 ["pop"] => 1 ["add"] => 1 ["sub"] => 1 ["imul"] => 1 ["mul"] => 1
        ["idiv"] => 1 ["div"] => 1 ["and"] => 1 ["or"] => 1 ["xor"] => 1 ["not"] => 1
        ["neg"] => 1 ["inc"] => 1 ["dec"] => 1 ["cmp"] => 1 ["test"] => 1 ["call"] => 1
        ["jmp"] => 1 ["je"] => 1 ["jne"] => 1 ["jg"] => 1 ["jge"] => 1 ["jl"] => 1
        ["jle"] => 1 ["ja"] => 1 ["jae"] => 1 ["jb"] => 1 ["jbe"] => 1 ["jnz"] => 1
        ["jz"] => 1 ["ret"] => 1 ["syscall"] => 1 ["nop"] => 1 ["sal"] => 1 ["sar"] => 1
        ["shl"] => 1 ["shr"] => 1 ["rol"] => 1 ["ror"] => 1 ["loop"] => 1 ["cld"] => 1
        ["std"] => 1 ["cmpsb"] => 1 ["stosb"] => 1 ["lodsb"] => 1 ["rep"] => 1
        ["repe"] => 1 ["repne"] => 1 ["section"] => 1 ["global"] => 1 ["extern"] => 1
        ["db"] => 1 ["dw"] => 1 ["dd"] => 1 ["dq"] => 1 ["resb"] => 1 ["resw"] => 1
        ["resd"] => 1 ["resq"] => 1
        [_] => 0
    end
end

# -- flag: the :asm body is text compile-time code made (emit), on one
# line: then its tokens are put on lines (l2c takes the source's text when
# the tokens have one)
word made-asm?
    cur @ ct-heap < cur @ ct-stack >= or if
        0 ret
    end
    cur @
    begin
        dup src-end @ >= if
            drop 0 ret
        end
        dup c@ '\n' == if
            drop 0 ret
        end
        dup c@ '}' == if
            drop 1 ret
        end
        1 +
    again
end

# -- addr n: an :asm body read as tokens up to its } (a body made by a
# macro, as l2c rebuilds one): a line for each instruction or label, no
# space inside brackets or before a comma
word asm-from-tokens
    pool-free @ 1 0
    with start ls prev in
        begin
            token
            tok-len @ 0 == if
                "[parser-asm-invalid] missing '}' to terminate asm body" fail
            end
            "}" tok= if
                break
            end
            ls @ not if
                tok @ tok-len @ asm-starter? if
                    '\n' pool-byte
                else
                    prev @ '[' == tok @ c@ ']' == or tok @ c@ ',' == or not if
                        32 pool-byte
                    end
                end
            end
            tok @ tok-len @ pool-append
            ls 0 !
            prev tok @ tok-len @ + 1 - c@ !
            tok @ c@ ';' == if
                '\n' pool-byte
                ls 1 !
                prev 0 !
            end
        again
        start @ pool-free @ start @ -
    end
end

# fd -- flag: the file was read before (the same device and inode)
word imported?
    statbuf sys-fstat drop
    0
    nfiles @ for
        nfiles @ r@ - files entry
        with e in
            e @ 16 + @ statbuf @ == e @ 24 + @ statbuf 8 + @ == and
            e @ 48 + @ e @ 56 + @ alias @ alias-len @ s= and or
        end
    end
end

# path-addr path-len --: the length of the directory part, with its /
word dir-length
    with a n in
        n @
        begin
            dup 0 == if
                break
            end
            dup 1 - a @ + c@ '/' == if
                break
            end
            1 -
        again
    end
end

# addr n -- addr' n: a copy with a NUL after it
word c-string
    pool-free @
    with a n start in
        a @ n @ pool-append 0 pool-byte
        start @ n @
    end
end

# prefix-addr prefix-len -- path-addr path-len fd: the prefix and the
# token, opened (fd < 0 when it cannot be)
word open-at
    pool-free @
    with a n start in
        a @ n @ pool-append
        tok @ tok-len @ pool-append 0 pool-byte
        start @ pool-free @ start @ - 1 -
        over 0 0 sys-open
    end
end

# --: the import (the token) is found nowhere: l2c's report, with each
# place looked
word import-unresolved
    ct-tb-n @ 0
    with s nt in
        "[import-unresolved] cannot import '" tb-append tok @ tok-len @ tb-append "' from " tb-append
        file @ file-abs-path str-text tb-append "\ntried:" tb-append
        tok @ c@ '/' == if
            "\n  - " tb-append tok @ tok-len @ tb-append
        else
            file @ @ file @ @ file @ 8 + @ dir-length tried+
            "" tried+ "stdlib/" tried+
            2
            with i in
                while i @ nincs @ < do
                    i @ incs entry dup @ swap 8 + @ tried+
                    i i @ 1 + !
                end
            end
            0 incs entry dup @ swap 8 + @ tried+
            1 incs entry dup @ swap 8 + @ tried+
        end
        s @ tb-take str-text 0 0 0 0 fail-at
    end
end

# dir-addr dir-len --: "\n  - PATH" for the token in the directory (the
# path made absolute), unless an earlier line has it
word tried+
    ct-tb-n @
    with da dn s in
        "\n  - " tb-append
        ct-tb-n @
        with p in
            da @ c@ '/' != dn @ 0 == or if
                ct-tb ct-tb-n @ + 4096 2 79 syscall 0 > if
                    0
                    with m in
                        while ct-tb ct-tb-n @ + m @ + c@ 0 != do
                            m m @ 1 + !
                        end
                        ct-tb-n ct-tb-n @ m @ + !
                    end
                end
                "/" tb-append
            end
            da @ dn @ tb-append
            dn @ 0 > if
                da @ dn @ + 1 - c@ '/' != if "/" tb-append end
            end
            tok @ tok-len @ tb-append
            # (a line already there: this one dropped)
            ct-tb p @ + ct-tb-n @ p @ -
            with la ln in
                ct-tb 0
                with b j in
                    while j @ s @ ln @ - <= do
                        b @ j @ + ln @ la @ ln @ s= j @ 0 > and if
                            b @ j @ + 1 - c@ ' ' != if
                                0
                            else
                                j @ ln @ + s @ == if 1 else b @ j @ + ln @ + c@ 10 == end
                            end
                            if
                                ct-tb-n s @ ! ret
                            end
                        end
                        j j @ 1 + !
                    end
                end
            end
        end
    end
end

# The file is looked for next to the importing file, then as the path
# says, then in stdlib/ (as l2c looks, but for -I and its own directory).
word compile-import
    tok @ tok-line @ token
    with it il in
        imp-line il @ !
        it @
        with b in
            while b @ file @ 40 + @ > if b @ 1 - c@ '\n' != else 0 end do b b @ 1 - ! end
            imp-col it @ b @ - 1 + !
        end
        # (as l2c: an import first on its line takes the rest of the line,
        # one inside a line a quoted path)
        it @ first-on-line? if
            tok-len @ 0 == tok-line @ il @ != or if
                ct-tb-n @
                with s in
                    "[preprocessor-directive-invalid] empty import target in " tb-append
                    file @ file-abs-path str-text tb-append ":" tb-append il @ tb-dec
                    s @ tb-take str-text 0 0 0 il @ fail-at
                end
            end
        else
            tok-len @ 3 < tok @ c@ '"' != or if
                ct-tb-n @
                with s in
                    "[import-malformed] 'import' must be followed by a non-empty string literal path at " tb-append
                    file @ file-abs-path str-text tb-append ":" tb-append tb-dsp-at ", got '" tb-append
                    tok @ tok-len @ tb-append "'" tb-append
                    s @ tb-take str-text fail
                end
            end
        end
    end
    tok-len @ 0 == if
        "import without a path" fail
    end
    tok @ c@ '"' == if
        tok tok @ 1 + !
        tok-len tok-len @ 2 - !
    end
    imp-ta tok @ ! imp-tn tok-len @ !
    find-import
    dup 0 < if
        import-unresolved
    end
    # as P, on the line
    peek-token "as" s= if
        tok-line @
        token
        tok-line @ == if
            token
            alias tok @ ! alias-len tok-len @ !
        else
            "import ... as on lines of their own is not taken" fail
        end
    end
    with a n fd in
        # (the import, for the lints: the file it is in, its place, its
        # target and the file it reads)
        nedges @ 48 * edges +
        with g in
            g @ file @ ! g @ 8 + imp-line @ ! g @ 16 + imp-col @ !
            g @ 24 + imp-ta @ ! g @ 32 + imp-tn @ ! g @ 40 + 0 !
            nedges nedges @ 1 + !
            begin
                fd @ imported? if
                    fd @ imported-file g @ 40 + swap !
                    fd @ sys-close drop
                else
                    g @ 40 + nfiles @ files entry !
                    a @ n @ fd @ compile-file
                end
                break
            again
        end
    end
    alias-len 0 !
end

inline word imp-line 0x20000ad0 end     # the import being read: its line and
inline word imp-col 0x20000ad8 end      # column (bytes from 1), its target
inline word imp-ta 0x20000ae0 end
inline word imp-tn 0x20000ae8 end

# fd -- file: the file read before that is the one open
word imported-file
    statbuf sys-fstat drop
    0
    nfiles @ for
        nfiles @ r@ - files entry
        with e in
            e @ 16 + @ statbuf @ == e @ 24 + @ statbuf 8 + @ == and
            e @ 48 + @ e @ 56 + @ alias @ alias-len @ s= and if drop e @ end
        end
    end
end

# flags "OPTIONS": l2c's options; l2s takes the -I directories (next to the
# file) and -D names, and leaves the rest (-l ... are for the linker)
word compile-flags
    token
    tok @ c@ '"' != if
        "expected a string after flags" fail-tok
    end
    tok @ 1 + tok-len @ 2 - flags-text
end

# addr n --: the options
word flags-text
    0
    with a n take in
        while n @ 0 > do
            while n @ 0 > if a @ c@ 33 < else 0 end do
                a a @ 1 + ! n n @ 1 - !
            end
            a @
            while n @ 0 > if a @ c@ 32 > else 0 end do
                a a @ 1 + ! n n @ 1 - !
            end
            a @ over -
            with w wn in
                take @ 1 == if
                    w @ wn @ add-inc
                end
                take @ 2 == if
                    w @ wn @ add-define
                end
                take @ 0 == wn @ 2 >= and if
                    w @ 2 "-I" s= if
                        wn @ 2 == if
                            take 1 !
                        else
                            w @ 2 + wn @ 2 - add-inc
                        end
                    end
                    w @ 2 "-D" s= if
                        wn @ 2 == if
                            take 2 !
                        else
                            w @ 2 + wn @ 2 - add-define
                        end
                    end
                    # (l2c's options l2s takes, as on the command line)
                    w @ 2 "--" s= if
                        w @ wn @ long-option? drop
                    end
                else
                    take 0 !
                end
            end
        end
    end
end

# addr n --: an -I directory, next to the file (a relative one; on the
# command line, as it is)
word add-inc
    pool-free @
    with a n start in
        file @ 0 != if a @ c@ '/' != else 0 end if
            file @ @ file @ 8 + @ dir-length
            file @ @ swap pool-append
        end
        a @ n @ pool-append
        '/' pool-byte
        nincs @ incs entry
        dup start @ !
        8 + pool-free @ start @ - !
        nincs nincs @ 1 + !
    end
end

# The directory of l2s's own executable, and its stdlib/, last among the
# directories imports are looked for in (as l2c's): the first two of incs
word add-own-dirs
    nincs 2 !
    "/proc/self/exe" drop pool-free @ 4096 3 89 syscall
    dup 0 <= if
        drop ret
    end
    pool-free @ swap over swap dir-length
    with a n in
        pool-free a @ n @ + !
        0 incs entry
        dup a @ !
        8 + n @ !
        pool-free @
        a @ n @ pool-append "stdlib/" pool-str
        1 incs entry
        dup rot !
        8 + n @ 7 + !
    end
end

# The forms of the input, an error the parser may go on after skipping to
# the next one
word compile-top
    jb @ jb 8 + @ jb 16 + @ jb 24 + @ jb 32 + @ jb-on @
    with j0 j1 j2 j3 j4 j5 in
        jb-on 1 !
        jb-set drop
        compile-forms
        jb j0 @ ! jb 8 + j1 @ ! jb 16 + j2 @ ! jb 24 + j3 @ ! jb 32 + j4 @ ! jb-on j5 @ !
    end
end

word compile-forms
    begin
        ct-pend-n @ 0 > if
            ct-pend ct-pend-n @ ct-str
            ct-pend-n 0 !
            str-text over + push-input
        end
        token
        disp-set
        tok-len @ 0 == if
            break
        end
        prio-check
        rewrite? if
            continue
        end
        "word" tok= if
            compile-word continue
        end
        ":asm" tok= if
            compile-asm continue
        end
        ":py" tok= if
            body-form? drop continue
        end
        "import" tok= if
            compile-import continue
        end
        "const" tok= if
            compile-const continue
        end
        "extern" tok= if
            compile-extern continue
        end
        "flags" tok= if
            compile-flags continue
        end
        "callback" tok= if
            compile-callback continue
        end
        "cimport" tok= if
            compile-cimport continue
        end
        "struct" tok= if
            compile-struct continue
        end
        "cstruct" tok= if
            0 compile-cstruct continue
        end
        "cunion" tok= if
            1 compile-cstruct continue
        end
        "immediate" tok= "compile-only" tok= or if
            last-entry @ 0 != if
                last-entry @ 112 + @ 2048 band if
                    "cannot be " last-entry @ "runtime-only" modifier-conflict
                end
                on last-on @ !
                nrefs last-nrefs @ !
                pushed -1 !
                last-entry @ 32 + 6 !
                last-entry @ 88 + -1 !
                last-entry @ 112 +
                dup @ "immediate" tok= if 1 else 4 end bor !
            end
            continue
        end
        "on-event" tok= if
            compile-on-event continue
        end
        "emit-event" tok= if
            compile-emit-event continue
        end
        "compile-time" tok= if
            ct-only-last
            last-entry 0 !
            0 compile-time-now drop continue
        end
        "noinline" tok= "preserve" tok= or if
            continue
        end
        "runtime-only" tok= "runtime" tok= or if
            last-entry @ 0 != if
                last-entry @ 112 + @ 1 band if
                    "cannot be runtime-only" last-entry @ "immediate" modifier-conflict
                end
                last-entry @ 112 + @ 4 band if
                    "cannot be runtime-only" last-entry @ "compile-only" modifier-conflict
                end
                last-entry @ 112 + dup @ 2048 bor !
            end
            continue
        end
        last-entry 0 !
        "macro" tok= if
            compile-macro continue
        end
        "inline" tok= if
            token
            ":asm" tok= if
                force-inline 1 !
                compile-asm
                force-inline 0 !
                continue
            end
            "preserve" tok= if
                token
                pres 1 !
            end
            ":asm" tok= if
                force-inline 1 !
                compile-asm
                force-inline 0 !
                continue
            end
            "word" tok= not if
                "[definition-modifier-invalid] 'inline' must be followed by 'word', ':asm', or 'preserve'" fail
            end
            compile-inline continue
        end
        "priority" tok= if
            pr-tok dsp @ ! pr-len dsp-len @ ! pr-line dsp-line @ ! pr-file dsp-file @ !
            token parse-number not if
                "expected a priority" fail-tok
            end
            prio swap ! prio-set 1 !
            continue
        end
        find-word dup 0 != if
            dup 32 + @ 5 == if
                expand-macro continue
            end
            dup 32 + @ 6 == if
                ct-use continue
            end
        end
        drop
        "end" tok= if
            ct-tb-n @
            with s in
                "[parser-unexpected-end] unexpected 'end' at " tb-append tb-tok-at
                s @ tb-take str-text fail-tok
            end
        end
        top-form
    again
end

# --: "LINE:COLUMN" of the token
word tb-tok-at tok-line @ tb-dec ":" tb-append tok-column tb-dec end

# --: and of the token dispatched
word tb-dsp-at dsp-line @ tb-dec ":" tb-append dsp @ col-of tb-dec end

# A token outside a definition that is no form: as l2c, an error of the
# emission (the first, reported once the input is read)
word top-form
    tl-file @ 0 == if
        tl-tok tok @ ! tl-len tok-len @ ! tl-line tok-line @ ! tl-file file @ ! tl-col tok-column !
    end
end

# --: the error of a token outside a definition, if one was read
word top-form-check
    tl-file @ 0 != if
        ct-tb-n @
        with s in
            tok tl-tok @ ! tok-len tl-len @ !
            "[emission-top-level-form] " tb-append
            tok @ c@ '"' == parse-number nip or parse-float nip or if
                "top-level literals or word references are not supported yet" tb-append
            else
                find-word 0 != if "word '" else "unknown word '" end tb-append tl-tok @ tl-len @ tb-append
                find-word 0 != if "' used outside a definition" else "' outside a definition" end tb-append
            end
            "global" tok= "sized_global" tok= or find-word 0 == and if
                ct-tb-n @
                with t in
                    "'" tb-append tok @ tok-len @ tb-append "' is defined in gvars.sl: add `import gvars.sl`" tb-append
                    t @ tb-take str-text note+
                end
            else
                "only definitions (word, :asm, ...) may appear at the top level" note+
            end
            dg-col tl-col @ ! dg-len 1 ! dg-line tl-line @ ! dg-noctx 1 !
            s @ tb-take str-text 0 0 tl-file @ tl-line @ fail-at
        end
    end
end

# what-addr what-n entry is-addr is-n --: "word 'NAME' is IS and WHAT"
# (WHAT "cannot be " for the modifier read): an error
word modifier-conflict
    ct-tb-n @
    with wa wn e ia in2 s in
        "[definition-modifier-invalid] word '" tb-append e @ @ e @ 8 + @ tb-append "' is " tb-append
        ia @ in2 @ tb-append " and " tb-append wa @ wn @ tb-append
        wn @ 10 == if
            tok @ tok-len @ tb-append
        end
        s @ tb-take str-text fail-tok
    end
end

# path-addr path-len fd --: the file's text read and compiled
# ---- --emit-tokens: the source file's tokens, as l2c's tokenizer reads them

inline word et-line 0x20000a38 end      # the line of the place being read
inline word et-start 0x20000a40 end     # and the text's start

# start end --: each token of the text printed (LINE:COLUMN, a tab, the
# token: in double quotes, escaped, when it has control characters), and
# exit; an :asm or :py body is one token, as l2c's reader has it
word emit-tokens
    obuf errbuf ! on 0 ! et-line 1 !
    over et-start swap !
    0 0 0
    with p e st py inq in
        begin
            # (an :asm or :py body: from its first non-space to its `}`)
            st @ 4 == if
                st 0 !
                p @ e @ py @ if et-py-end else et-asm-end end
                dup 0 != if
                    with c in
                        while p @ c @ < if p @ c@ c-space? else 0 end do
                            p @ et-step p p @ 1 + !
                        end
                        p @ c @ < if
                            p @ c @ p @ - et-put
                            while p @ c @ < do p @ et-step p p @ 1 + ! end
                        end
                    end
                else
                    drop
                end
            end
            # (in a quotation, an :asm body's `;` comment is one token)
            st @ 5 == if
                p @
                with i in
                    while i @ e @ < if i @ c@ c-space? else 0 end do i @ et-step i i @ 1 + ! end
                    i @ e @ < if i @ c@ ';' == else 0 end if
                        i @
                        with j in
                            while j @ e @ < if j @ c@ '\n' != else 0 end do j j @ 1 + ! end
                            i @ j @ i @ - et-put
                            p j @ !
                        end
                    else
                        p i @ !
                    end
                end
            end
            p @ e @ et-next
            dup 0 == if
                2drop break
            end
            with a n in
                a @ n @ et-put
                n @ for a @ n @ + r@ - et-step end
                # (written as the buffer fills)
                on @ 0xc0000 > if
                    1 errbuf on @ write-all on 0 !
                end
                a @ n @ "`" s= if
                    inq inq @ not ! st @ 5 == if st 0 ! end
                else st @ 5 == if
                    a @ n @ "}" s= if st 0 ! end
                else
                    a @ n @ ":asm" s= a @ n @ ":py" s= or
                    with hd in
                        st @ 0 == if
                            hd @ if st 1 ! py a @ 1 + c@ 'p' == ! end
                        else st @ 1 == if
                            st 2 !
                        else st @ 2 == if
                            a @ n @ "(" s= py @ not and if
                                st 3 !
                            else hd @ if
                                st 1 ! py a @ 1 + c@ 'p' == !
                            else
                                st 0 !
                                a @ n @ "{" s= if
                                    inq @ if py @ not if st 5 ! end else st 4 ! end
                                end
                            end end
                        else
                            a @ n @ ")" s= if st 2 ! end
                        end end end
                    end
                end end
                p a @ n @ + !
            end
        again
    end
    1 errbuf on @ write-all
    0 exit
end

# addr --: et-line past the byte at addr
word et-step
    c@ '\n' == if et-line et-line @ 1 + ! end
end

# addr n --: a token printed, at its place
word et-put
    with a n in
        et-line @ put-dec ":" type
        # (the column in code points, from the line's start)
        a @ 0
        with b c in
            while b @ et-start @ > if b @ 1 - c@ dup '\n' != swap '\r' != and else 0 end do b b @ 1 - ! end
            while b @ a @ < do
                b @ c@ 0xc0 band 0x80 != if c c @ 1 + ! end
                b b @ 1 + !
            end
            c @ 1 + put-dec
        end
        "\t" type
        0
        with k in
            n @ for
                a @ n @ + r@ - c@ dup 32 < swap 127 == or if k 1 ! end
            end
            k @ if
                '"' emit
                n @ for
                    a @ n @ + r@ - c@
                    with c in
                        c @ '\\' == c @ '"' == or if '\\' emit c @ emit
                        else c @ '\n' == if "\\n" type
                        else c @ '\t' == if "\\t" type
                        else c @ '\r' == if "\\r" type
                        else c @ 32 < c @ 127 == or if
                            "\\x" type c @ 4 shr et-hex emit c @ 15 band et-hex emit
                        else
                            c @ emit
                        end end end end end
                    end
                end
                '"' emit
            else
                a @ n @ type
            end
        end
        nl
    end
end

# n -- c: a hex digit (lowercase)
word et-hex
    dup 10 < if '0' + else 'a' + 10 - end
end

# start end -- close: the `}` ending an :asm body (0: none); `;` comments
# and quotes cannot end it
word et-asm-end
    with i e in
        while i @ e @ < do
            i @ c@
            with c in
                c @ '}' == if i @ ret end
                c @ ';' == if
                    while i @ e @ < if i @ c@ '\n' != else 0 end do i i @ 1 + ! end
                else c @ '\'' == c @ '"' == or c @ '`' == or if
                    i @ 1 +
                    with j in
                        while j @ e @ < if j @ c@ dup '\n' != swap c @ != and else 0 end do j j @ 1 + ! end
                        j @ e @ < if j @ c@ c @ == else 0 end if j @ 1 + else j @ end
                        i swap !
                    end
                else
                    i i @ 1 + !
                end end
            end
        end
        0
    end
end

# start end -- close: the `}` ending a :py body (0: none): raw Python, its
# comments, strings (triple-quoted too) and braces
word et-py-end
    0
    with i e d in
        while i @ e @ < do
            i @ c@
            with c in
                c @ '}' == if
                    d @ 0 == if i @ ret end
                    d d @ 1 - ! i i @ 1 + !
                else c @ '{' == if
                    d d @ 1 + ! i i @ 1 + !
                else c @ '#' == if
                    while i @ e @ < if i @ c@ '\n' != else 0 end do i i @ 1 + ! end
                else c @ '\'' == c @ '"' == or if
                    i @ 2 + e @ < if i @ 1 + c@ c @ == i @ 2 + c@ c @ == and else 0 end if
                        i @ 3 + 0
                        with from found in
                            from @
                            with k in
                                while k @ 2 + e @ < found @ not and do
                                    k @ c@ c @ == k @ 1 + c@ c @ == and k @ 2 + c@ c @ == and
                                    k @ from @ odd-backslashes? not and if
                                        found 1 !
                                    else
                                        k k @ 1 + !
                                    end
                                end
                                found @ if k @ 3 + else e @ end i swap !
                            end
                        end
                    else
                        i @ 1 +
                        with j in
                            while j @ e @ < if j @ c@ dup c @ != swap '\n' != and else 0 end do
                                j @ c@ '\\' == if j j @ 2 + ! else j j @ 1 + ! end
                            end
                            j @ e @ < if j @ c@ c @ == else 0 end if j @ 1 + else j @ end
                            i swap !
                        end
                    end
                else
                    i i @ 1 + !
                end end end end
            end
        end
        0
    end
end

# addr floor -- flag: an odd run of backslashes before addr (from floor on)
word odd-backslashes?
    0
    with a f k in
        while a @ f @ > if a @ 1 - c@ '\\' == else 0 end do
            k k @ 1 + ! a a @ 1 - !
        end
        k @ 1 band
    end
end

# c -- flag: one of the reader's tokens of one character
word et-single?
    dup '(' == over ')' == or over '{' == or over '}' == or over ';' == or
    over ',' == or over '[' == or swap ']' == or
end

# p end -- addr n: the next token (0 0 at the end), et-line its line
word et-next
    with p e in
        while p @ e @ < do
            p @ c@
            with c in
                c @ '"' == if
                    p @ 1 + 0
                    with i esc in
                        while i @ e @ < do
                            i @ c@
                            with d in
                                esc @ if
                                    esc 0 !
                                else d @ '\\' == if
                                    esc 1 !
                                else d @ '"' == if
                                    p @ i @ 1 + p @ - ret
                                end end end
                            end
                            i i @ 1 + !
                        end
                        2 "[error] unterminated string literal\n" sys-write drop 1 exit
                    end
                end
                c @ '\'' == if
                    p @ 1 + 0
                    with j closed in
                        while j @ e @ < closed @ not and do
                            j @ c@ '\\' == j @ 1 + e @ < and if
                                j j @ 2 + !
                            else
                                j @ c@ '\'' == if closed 1 ! end
                                j j @ 1 + !
                            end
                        end
                        closed @ not if
                            2 "[error] [lexer-unterminated-char] unterminated character literal\n" sys-write drop 1 exit
                        end
                        p @ j @ p @ - ret
                    end
                end
                c @ '#' == if
                    while p @ e @ < if p @ c@ dup '\n' != swap '\r' != and else 0 end do p p @ 1 + ! end
                    continue
                end
                c @ '`' == if p @ 1 ret end
                c @ '\\' == p @ 1 + e @ < and if p @ 1 + c@ '`' == else 0 end if p @ 2 ret end
                c @ et-single? if p @ 1 ret end
                c @ c-space? if
                    p @ et-step p p @ 1 + !
                    continue
                end
                p @
                with i in
                    while i @ e @ < if i @ et-sep? not else 0 end do
                        i i @ 1 + !
                    end
                    p @ i @ p @ - ret
                end
            end
        end
        0 0
    end
end

# addr -- flag: a word ends before the byte at addr
word et-sep?
    dup c@
    with a c in
        c @ c-space? c @ '"' == or c @ '\'' == or c @ '#' == or c @ '`' == or
        c @ et-single? or
        c @ '\\' == if a @ 1 + c@ '`' == else 0 end or
    end
end

word compile-file
    with a n fd in
        fd @ statbuf sys-fstat drop
        nfiles @ files entry
        dup a @ !
        dup 8 + n @ !
        dup 16 + statbuf @ !
        dup 24 + statbuf 8 + @ !
        dup 48 + alias @ !
        dup 56 + alias-len @ !
        nfiles nfiles @ 1 + !
        src-free @
        with rec start in
            begin
                fd @ src-free @ 1048576 sys-read
                # (a file that cannot be read, a directory, is an empty
                # text, as l2c reads it)
                dup 0 > if
                    src-free @ + src-free swap !
                else
                    drop break
                end
            again
            fd @ sys-close drop
            alias-len @ 0 > if
                start @ src-free @ alias-rename
                drop start swap !
                alias-len 0 !
            end
            rec @ 32 + src-free @ !
            rec @ 40 + start @ !
            cur @ src-end @ lineno @ file @ mfloor @
            with oc oe ol of omf in
                cur start @ ! src-end src-free @ ! lineno 1 ! file rec @ ! mfloor mdepth @ !
                opt-tokens @ of @ 0 == and if
                    start @ src-free @ emit-tokens
                end
                start @ src-free @ preprocess
                lex-prescan
                compile-top
                cur oc @ ! src-end oe @ ! lineno ol @ ! file of @ ! mfloor omf @ !
            end
        end
    end
end

# The built-in syscall: [*, args ... , count | number] -> [* | result]
# -- addr n: the syscall word's body (the arguments, their count and the
# call's number on the data stack)
word syscall-body
    "    mov rax, [r12]\n    mov rcx, [r12 + 8]\n    add r12, 16\n    cmp rcx, 6\n    jle .args\n    mov rcx, 6\n.args:\n    cmp rcx, 6\n    jl .a5\n    mov r9, [r12]\n    add r12, 8\n.a5:\n    cmp rcx, 5\n    jl .a4\n    mov r8, [r12]\n    add r12, 8\n.a4:\n    cmp rcx, 4\n    jl .a3\n    mov r10, [r12]\n    add r12, 8\n.a3:\n    cmp rcx, 3\n    jl .a2\n    mov rdx, [r12]\n    add r12, 8\n.a2:\n    cmp rcx, 2\n    jl .a1\n    mov rsi, [r12]\n    add r12, 8\n.a1:\n    cmp rcx, 1\n    jl .call\n    mov rdi, [r12]\n    add r12, 8\n.call:\n    syscall\n    sub r12, 8\n    mov [r12], rax"
end

word put-syscall
    "w_syscall:" say
    syscall-body say
    "    ret" say
end

# The default start: argc and argv kept, the stacks set, main called, the
# value it leaves the exit code.
word put-start
    "global _start" say
    "_start:" say
    "    mov rdi, [rsp]" say
    "    lea rsi, [rsp + 8]" say
    "    mov [rel sys_argc], rdi" say
    "    mov [rel sys_argv], rsi" say
    "    lea r12, [rel dstack_top]" say
    "    lea r13, [rel rstack_top]" say
    put-start-checks
    "    call w_main" say
    "    xor edi, edi" say
    "    lea rcx, [rel dstack_top]" say
    "    cmp r12, rcx" say
    "    je .exit" say
    "    mov rdi, [r12]" say
    ".exit:" say
    "    mov eax, 60" say
    "    syscall" say
end

# After the program's words: syscall, the start (unless the program has its
# own), the strings, and the stacks and buffers l2c's runtime has.
word epilogue
    put-aliases
    put-syscall
    opt-lib @ if
        opt-cabi @ if
            put-sysv-wrappers
        end
    else
        own-start @ if
            # (main by that name, for the :asm _start, which calls it)
            "main:" say
            "    jmp w_main" say
        else
            put-start
        end
    end
    put-check-routines
    "section .data" say
    nstrings @ for
        nstrings @ r@ -
        with k in
            "S" type k @ put-dec ": db " type
            k @ strings entry dup @ swap 8 + @
            with a n in
                n @ for
                    a @ n @ + r@ - c@ put-dec "," type
                end
            end
            "0" say
        end
    end
    ct-data ct-data-n @ type
    opt-ch @ opt-lib @ not and if
        put-crash-data
    end
    opt-wt @ if
        put-word-table
    end
    opt-se @ if
        put-source-embed
    end
    "section .bss" say
    nbss @ for
        nbss @ r@ -
        "alignb 16" say
        "B" type dup put-dec ": resq " type bss entry @ 1 + put-dec nl
    end
    "%define DSTK_BYTES 8388608" say
    "%define RSTK_BYTES 8388608" say
    "%define PRINT_BUF_BYTES 128" say
    ct-pre-n @ if
        "section .text" say
        ct-pre ct-pre-n @ type
        "section .bss" say
    end
    ct-bss ct-bss-n @ type
    opt-ch @ if
        "alignb 16" say
        "__l2_crash_stack: resb 16384" say
    end
    # (compile-time code's bss in place of the runtime's has its symbols)
    bss-set @ if
        "l2_c_stacks: resq 2" say
        ret
    end
    opt-sg @ if
        "dstack_guard: resb 8192" say
    end
    "dstack: resb " type opt-dsz @ dup 0 == if drop 8388608 end put-dec nl
    "dstack_top:" say
    opt-sg @ if
        "rstack_guard: resb 8192" say
    end
    "rstack: resb " type opt-rsz @ dup 0 == if drop 8388608 end put-dec nl
    "rstack_top:" say
    "global print_buf" say
    "global print_buf_end" say
    "global persistent" say
    "print_buf: resb 128" say
    "print_buf_end:" say
    "alignb 16" say
    "persistent: resb 64" say
    "global list_capture_sp" say
    "global list_capture_tmp" say
    "global list_capture_stack" say
    "alignb 16" say
    "list_capture_sp: resq 1" say
    "list_capture_tmp: resq 1" say
    "list_capture_stack: resq 1024" say
    "l2_c_stacks: resq 2" say
end

# --: the options, on stdout, and exit 0
word usage
    obuf errbuf ! on 0 !
    "usage: l2s [options] [SOURCE.sl] [-- program arguments]" say
    nl
    "selfhost/l2s.sl: L2's compiler written in L2. It compiles SOURCE.sl (stdin" say
    "without one) to NASM assembly and builds the program with nasm and ld." say
    nl
    "options:" say
    "  -h, --help          show this help and exit" say
    "  -o OUTPUT           output path: a.out, or libSTEM.so, libSTEM.a or STEM.o" say
    "                      for --artifact shared, static and obj, or STEM.asm with" say
    "                      --emit-asm; - writes the assembly to stdout" say
    "  -I DIR              add an import search path (repeatable)" say
    "  -D NAME             define NAME for ifdef/ifndef (repeatable)" say
    "  -l LIB              link a library: -l m, -l libfoo.so, or a path" say
    "  -L DIR, -Wl,OPT     passed to ld; FILE.o, FILE.a and FILE.so are linked" say
    "  --artifact KIND     exe (default), shared, static, obj or module" say
    "  --c-abi             SysV C wrappers for the words and a C header beside the" say
    "                      output (with --artifact shared, static or obj)" say
    "  --emit-asm          write the assembly and stop" say
    "  --run               run the program once built, with the arguments after --" say
    "                      (l2s exits with its status)" say
    "  --no-artifact       compile only: write nothing" say
    "  --ct-run-main       build and run the program, l2s's exit status its own" say
    "  --ct-argv ARG       an argument for the program --ct-run-main runs" say
    "                      (repeatable)" say
    "  --script            --no-artifact --ct-run-main" say
    "  --leak-check        run the program under ptrace and report the memory it" say
    "                      leaves mapped and the descriptors it leaves open" say
    "  --check-rstack      check each word's return stack (at run and compile time)" say
    "  --check-dstack      check each word's data stack inputs at run time" say
    "  --stack-guard       a guard page below the data stack" say
    "  --crash-handler     report a crash with the word it happened in" say
    "  --word-table        emit l2_word_table (for libl2's eval)" say
    "  --source-embed      embed the source in the program" say
    "  --check             validate the source: parse and compile, write nothing" say
    "  -W NAME             enable a warning: redefine, a lint (self-recursion," say
    "                      unreachable, idiom, typed-effects, exit-code," say
    "                      main-effect, unused, unused-import), or all" say
    "  --lint              every warning and lint (as -W all)" say
    "  --Werror            treat all warnings as errors" say
    "  --check-references  report every unknown word in all definitions" say
    "  --no-stack-check    no stack effect check (its warnings of words' and" say
    "                      call sites' stack effects)" say
    "  --no-extern-type-check" say
    "                      no check of the arguments C functions are given" say
    "  --error-limit N     stop after N errors (default: 20)" say
    "  --ct-max-depth N    nested compile-time calls (default: 1000)" say
    "  --macro-expansion-limit N" say
    "                      nested macro expansion depth (default: 256)" say
    "  --stack-size BYTES, --rstack-size BYTES" say
    "                      the data and return stacks' sizes (default: 8 MiB)" say
    "  --strip, --small    drop the symbol table from the executable (ld -s)" say
    "  --no-events         no compiler events: no handlers, no error recovery" say
    "  --version           print the version and exit" say
    "  --diagnostics-format text|json|sarif" say
    "                      how errors and warnings are reported on stderr: text," say
    "                      json (one object per line, with fix-its) or sarif (one" say
    "                      SARIF 2.1.0 log at exit)" say
    "  --explain CODE      print what a diagnostic code means (as in error[CODE])" say
    "                      and exit" say
    "  --emit-tokens       print the tokens of the source file (LINE:COLUMN TOKEN)" say
    "                      and exit" say
    "  --no-dce            emit every word, even ones main never reaches" say
    "  --fast-build        no checks (l2c's: no optimizations either)" say
    "  -O0..-O3, --no-cache, --no-auto-inline, --no-peephole," say
    "  --no-folding, --no-loop-unroll, --no-string-dedup, --no-asm-opt, --force," say
    "  --align, --no-events-json, -v/--verbose N, --temp-dir DIR," say
    "  --ct-time-limit S, --ct-memory-limit MB, --max-expansions N" say
    "                      l2c's (its optimizer, cache and budgets), taken and" say
    "                      ignored" say
    nl
    1 errbuf on @ write-all
    0 exit
end


# addr n -- flag: a file the linker takes (.o, .a, or a .so)
word link-file?
    with a n in
        n @ 2 > if
            a @ n @ + 2 - 2 ".o" s= a @ n @ + 2 - 2 ".a" s= or if
                1 ret
            end
        end
        a @ n @ ".so" has-text?
    end
end

# addr n --: in single quotes for sh, a space before it
word tb-quoted
    with a n in
        " '" tb-append
        n @ for
            a @ n @ + r@ - c@
            dup '\'' == if
                drop "'\\''" tb-append
            else
                tb-byte
            end
        end
        "'" tb-append
    end
end

# addr n --: -l's argument, as l2c passes it to ld
word tb-lib
    with a n in
        a @ n @ "/" has-text? if
            a @ n @ tb-quoted ret
        end
        a @ n @ ".so" has-text? a @ n @ ".a" has-text? or if
            " -l:" tb-append a @ n @ tb-append ret
        end
        " -l" tb-append a @ n @ tb-append
    end
end

# --: the arguments for the linker (-l, -L, -Wl, and the files it takes)
word tb-link-args
    1 0
    with i skip in
        while i @ run-from @ if run-from @ 1 - else argc end < do
            argv i @ 8 * + @ dup strlen
            with a n in
                skip @ if
                    skip 0 !
                else a @ n @ "-l" s= if
                    i i @ 1 + !
                    i @ argc < if
                        argv i @ 8 * + @ dup strlen tb-lib
                    end
                else a @ n @ "-L" s= if
                    i i @ 1 + !
                    i @ argc < if
                        " -L" tb-append argv i @ 8 * + @ dup strlen tb-append
                    end
                else a @ n @ "-l" starts-with? if
                    a @ 2 + n @ 2 - tb-lib
                else a @ n @ "-L" starts-with? a @ n @ "-Wl," starts-with? or if
                    a @ n @ tb-quoted
                else a @ n @ "-I" s= a @ n @ "-D" s= or a @ n @ "-o" s= or a @ n @ "--artifact" s= or if
                    skip 1 !
                else a @ c@ '-' != a @ n @ link-file? and if
                    a @ n @ tb-quoted
                end
            end
            i i @ 1 + !
        end
    end
end

# -- addr n: the input's name without its directory and suffix ("a" for
# stdin)
word input-stem
    in-path @ 0 == if
        "a" ret
    end
    in-path @ dup strlen
    with a n in
        n @ 0
        with e b in
            n @
            with j in
                while j @ 0 > do
                    a @ j @ 1 - + c@ '/' == if
                        b j @ ! j 0 !
                    else
                        j j @ 1 - !
                    end
                end
            end
            n @
            with j in
                while j @ b @ 1 + > do
                    a @ j @ 1 - + c@ '.' == if
                        e j @ 1 - ! j b @ !
                    else
                        j j @ 1 - !
                    end
                end
            end
            a @ b @ + e @ b @ -
        end
    end
end

# --: out-path set to the output's default when -o is not given
word default-output
    out-path @ if
        ret
    end
    pool-free @
    opt-asm @ if
        input-stem pool-str ".asm" pool-str
    else art-kind @ 1 == if
        "lib" pool-str input-stem pool-str ".so" pool-str
    else art-kind @ 2 == if
        "lib" pool-str input-stem pool-str ".a" pool-str
    else art-kind @ 3 == if
        input-stem pool-str ".o" pool-str
    else
        "a.out" pool-str
    end
    0 pool-byte
    out-path swap !
end

# path --: the assembly written to the file (a C string)
word write-code
    0x241 420 sys-open
    dup 0 < if
        "cannot write the output" die
    end
    dup code on @ write-all
    sys-close drop
end

# -- flag: the program calls C functions (then libc is linked)
word uses-c?
    code on @ "\nextern " has-text?
end

# --: the assembly written (--emit-asm), or the artifact built from it by
# nasm and ld (or ar), as l2c builds it
word write-output
    default-output
    opt-cabi @ asm-out @ not and if
        write-c-header
    end
    asm-out @ if
        out-fd @ code on @ write-all ret
    end
    opt-asm @ if
        out-path @ write-code ret
    end
    0 asm-tmp drop write-code
    out-path @ dup strlen
    ct-tb-n @
    with oa on2 s in
        # (an object: nasm writes the output; otherwise a temporary one)
        "nasm -f elf64 -o" tb-append
        art-kind @ 3 == if
            oa @ on2 @ tb-quoted
        else
            0 asm-tmp tb-quoted-o
        end
        0 asm-tmp tb-quoted " >&2 && " tb-append
        art-kind @ 2 == if
            "rm -f" tb-append oa @ on2 @ tb-quoted " && ar rcs" tb-append oa @ on2 @ tb-quoted
            0 asm-tmp tb-quoted-o
        end
        art-kind @ 1 == if
            "ld -shared -o" tb-append oa @ on2 @ tb-quoted 0 asm-tmp tb-quoted-o
            uses-c? if
                " -lc -lm" tb-append
            end
            tb-link-args
        end
        art-kind @ 0 == if
            "ld -o" tb-append oa @ on2 @ tb-quoted 0 asm-tmp tb-quoted-o
            opt-strip @ if " -s" tb-append end
            ct-tb-n @
            tb-link-args
            with m in
                uses-c? ct-tb-n @ m @ > or if
                    " -dynamic-linker /lib64/ld-linux-x86-64.so.2" tb-append
                end
                uses-c? if
                    " -lc -lm" tb-append
                end
            end
        end
        art-kind @ 3 == if
            "true" tb-append
        end
        " >&2; s=$?; rm -f" tb-append 0 asm-tmp tb-quoted 0 asm-tmp tb-quoted-o "; exit $s" tb-append
        ct-tb s @ + ct-tb-n @ s @ - sh-run
        ct-tb-n s @ !
        0 != if
            "the program cannot be built (nasm, ld)" die
        end
    end
end

# addr n --: the path with .o after it, quoted
word tb-quoted-o
    with a n in
        " '" tb-append a @ n @ tb-append ".o'" tb-append
    end
end

# -- status: --run: the program built run with the arguments after --, its
# exit status
word run-built
    ct-tb-n @
    with s in
        out-path @ dup strlen
        with a n in
            a @ n @ "/" has-text? if
                a @ n @ tb-quoted
            else
                " './" tb-append a @ n @ tb-append "'" tb-append
            end
        end
        run-from @ if
            run-from @
            with i in
                while i @ argc < do
                    argv i @ 8 * + @ dup strlen tb-quoted
                    i i @ 1 + !
                end
            end
        end
        ct-tb s @ + ct-tb-n @ s @ - sh-run
        ct-tb-n s @ !
        8 shr 255 band
    end
end

word main
    heap-init
    lg-lim 0x1800000 !
    out-fd 1 !
    rec-limit 8 !
    nseps -1 !
    fault-init
    ct-init
    obuf code !
    src-free srcbuf !
    pool-free pool !
    brk -1 !
    "syscall" tok-len swap ! tok swap !
    add-word
    # (its body run by compile-time code too)
    dup 120 + syscall-body ct-str !
    publish
    # (first: an :asm body may name them extern, which nasm takes only
    # after their definition)
    "global sys_argc" say
    "global sys_argv" say
    # (libl2's eval reads the program's stack, as l2c's runtime has it)
    "global dstack" say
    "global dstack_top" say
    "global rstack" say
    "global rstack_top" say
    "section .data" say
    "sys_argc: dq 0" say
    "sys_argv: dq 0" say
    "section .text" say
    add-own-dirs
    file 0 !
    # l2s [options] [FILE] [-- ARGS] (see usage)
    0 0 1
    with input take i in
        while i @ argc < do
            argv i @ 8 * + @ dup strlen
            over c@ '-' == over 2 >= and if over 1 + c@ else 0 end
            with a n opt in
                a @ n @ "--" s= take @ 0 == and if
                    run-from i @ 1 + !
                    i argc !
                    continue
                end
                take @ 5 == if
                    take 0 !
                else take @ 6 == if
                    take-a @ take-n @ a @ n @ long-value
                    take 0 !
                else take @ 1 == if
                    a @ n @ add-inc
                    take 0 !
                else take @ 2 == if
                    a @ n @ add-define
                    take 0 !
                else take @ 3 == if
                    a @ n @ set-artifact
                    take 0 !
                else take @ 4 == if
                    out-path a @ !
                    take 0 !
                else opt @ '-' == if
                    a @ n @ "--artifact" s= if
                        take 3 !
                    else a @ n @ value-option? if
                        take 6 ! take-a a @ ! take-n n @ !
                    else
                        a @ n @ long-option
                    end end
                else opt @ 'o' == if
                    n @ 2 == if take 4 ! else out-path a @ 2 + ! end
                else opt @ 'I' == if
                    n @ 2 == if take 1 ! else a @ 2 + n @ 2 - add-inc end
                else opt @ 'D' == if
                    n @ 2 == if take 2 ! else a @ 2 + n @ 2 - add-define end
                else opt @ 'l' == opt @ 'L' == or if
                    # (for the linker: read again when it runs)
                    n @ 2 == if take 5 ! end
                else a @ n @ "-Wl," starts-with? if
                else a @ n @ "-h" s= if
                    usage
                else a @ n @ "-v" s= a @ n @ "-W" s= or if
                    take 6 ! take-a a @ ! take-n n @ !
                else opt @ 'W' == if
                    a @ 2 + n @ 2 - warn-option
                else opt @ 'O' == n @ 3 == and if
                    # (l2c's optimizer levels: l2s does without)
                else opt @ 0 != if
                    ct-tb-n @
                    with s in
                        "unknown option: " tb-append a @ n @ tb-append " (l2s --help lists them)" tb-append
                        ct-tb s @ + ct-tb-n @ s @ - die
                    end
                else a @ n @ link-file? if
                else input @ 0 != if
                    "more than one input file" die
                else
                    input a @ !
                end
            end
            i i @ 1 + !
        end
        take @ 0 != if
            "an option without its argument (-I, -D, -o, -l, -L, --artifact, ...)" die
        end
        input @ in-path swap !
        # (stdout is the assembly's only when -o - asks for it)
        opt-asm @ opt-noart @ not and out-path @ 0 != and if
            out-path @ c@ '-' == out-path @ 1 + c@ 0 == and asm-out swap !
        end
        opt-cabi @ opt-lib @ not and if
            "--c-abi requires --artifact shared, static, or obj" die
        end
        input @ 0 != if
            input @ dup strlen
            with a n in
                a @ 0 0 sys-open
                dup 0 < if
                    "cannot open the input" die
                end
                main-file nfiles @ files entry !
                input-dirless a @ n @ "/" has-text? not !
                a @ n @ rot compile-file
            end
        else
            "<stdin>" 0 compile-file
        end
    end
    compile-tail
    prio-set @ if
        ct-tb-n @
        with s in
            "[parser-priority-invalid] dangling priority " tb-append prio @ tb-dec
            " without following definition" tb-append
            dsp pr-tok @ ! dsp-len pr-len @ ! dsp-line pr-line @ ! dsp-file pr-file @ !
            s @ tb-take str-text fail-dsp
        end
    end
    dg-errs @ 0 > if
        dg-finish
    end
    top-form-check
    # (as l2c: main looked for before the words are emitted)
    "main" tok-len swap ! tok swap !
    find-word 0 == opt-lib @ not and if
        ltok-file @ 0 == if
            "[emission-main-missing] missing 'main' definition" fail
        end
        "[emission-main-missing] missing 'main' definition" ltok-at fail-at
    end
    # (the stack checks as l2c's emission begins: before its errors)
    rstack-check
    fx-analyse
    call-sites
    check-refs
    check-taints
    check-irecs
    rename-labels
    epilogue
    run-lints
    check-references
    dg-warns @ dg-errs @ or dg-n @ 0 > or if
        obuf @ on @ dg-finish on swap ! obuf swap !
    end
    sarif-log
    opt-leak @ if
        lk-run ret
    end
    opt-noart @ not if
        write-output
    end
    # (the program's output is l2s's, unless that is the assembly)
    opt-ctmain @ if
        asm-out @ if 2 else out-fd @ end run-program ret
    end
    opt-run @ opt-noart @ not and art-kind @ 0 == and opt-asm @ not and if
        run-built ret
    end
    0
end
