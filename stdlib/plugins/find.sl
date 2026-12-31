# find - makes the program one that finds words by an example: the plugin of `l2 find`
#
#   l2s -p find app.sl -o fd && ./fd '3 4 -> 7'
#
# The program is one that imports the library (find_all.sl) and the user's file.  Its words are looked at here: a word is tried
# only when its effect gives what it takes and leaves, all of it numbers, texts
# or lists, and nothing it calls, at any depth, makes a system call but for memory.
# The rest is left out, also what cannot be followed (never.sl's rules).
# main becomes find.sl's, with a line about each word.

import ../find.sl
import ../never.sl
import ../effect_items.sl
import short_circuit.sl

# The library's words for memory, whose system calls and locks are for memory
# alone, and those that end the program with a message (in the search: the try).
[* | name:any] -> [* | bool]
word _find-trusted?
    " " swap string-append " " string-append
    " halloc hrealloc hfree try_halloc try_hrealloc alloc realloc try_alloc map_alloc map_realloc map_free a_alloc a_alloc0 a_realloc a_free throw die _oom_die _oom_call _tls_lock _tls_unlock "
    swap string-contains?
end
compile-only

# A word that reads what it was not given: the arguments, the environment, the thread's notes.
[* | name:any] -> [* | bool]
word _find-outside?
    " " swap string-append " " string-append
    " arg active_arg arg_commented? getenv thread_note_read thread_note_write io-transfer-step "
    swap string-contains?
end
compile-only

# A word that only moves values: the search has its own.
[* | name:any] -> [* | bool]
word _find-stack-word?
    " " swap string-append " " string-append
    " dup drop ignore over swap rot -rot nip tuck 2dup 3dup 4dup 2drop 3drop 2swap 2over pick nrot depth nop "
    swap string-contains?
end
compile-only

# The word's effect and the first line of its comment (nil nil: no effect).
[*, name:any | def:any] -> [*, effect:any | about:any]
word _find-comment
    let name d in
        name ct-definition-kinds dup nil? if nil ret end
        name d ct-def-place dup nil? if 2drop "" ret end
        token-from-origin token-comment dup nil? if drop "" ret end
        "\n" string-split 0 list-get "#" "" _find-lstrip string-strip
    end
end
compile-only

# The text with its first character, when it is FIRST, replaced.
[*, text:a, first:any | with:any] -> [* | text:a]
word _find-lstrip
    let t a b in
        t a string-starts-with? if b t a string-length t string-length string-slice string-append else t end
    end
end
compile-only

# A letter for each value of a side: i an integer, f a float, PAIR for an address and
# a length, l a list, d a dyn_arr.sl's, q the cells of one (only left); nil when one is something else.
[*, items:any, pair:any | leaves:any] -> [* | letters:any]
word _find-letters
    let items pair leaves in
        "" 0 let out i in
            while i items list-length < do
                items i list-get let it in
                    i 1 + items list-length < and-if it items i 1 + list-get _vals-pair? end if
                        out pair string-append out! 1 i+!
                    else
                        it 0 list-get it 1 list-get dup _vals-form let name kind form in
                            # (a list of texts, `List(str)`, is none of these)
                            kind nil? if "" kind! end kind "List(str)" string-equal? if nil ret
                            elif kind "List" string-starts-with? if "d"
                            elif kind "Arr" string-starts-with? if "l"
                            elif form "any" string-equal? if
                                name _vals-address? if nil ret end
                                "i"
                            elif form "text" string-equal? if "s"
                            elif form "float" string-equal? if "f"
                            elif form "int" string-equal? form "enum" string-equal? or form "bits" string-equal? or if "i"
                            elif form "ptr" string-equal? if
                                name "arr" string-starts-with? name "list" string-starts-with? or if "l"
                                elif name "da" string-starts-with? if "d"
                                elif leaves name "sorted" string-contains? and if "q"
                                else nil ret end
                            else nil ret end
                            out swap string-append out!
                        end
                    end
                end
                1 i+!
            end
            out
        end
    end
end
compile-only

# The letters of an effect's sides (PAIR for an address and a length), the
# alternatives of the second with | between them (nil nil: the word cannot be tried).
[*, effect:any | pair:any] -> [*, takes:any | leaves:any]
word _find-shape
    let e pair in
        e "R:" string-contains? e "?" string-ends-with? or if nil nil ret end
        e _vals-sides let sides in
            sides nil? if nil nil ret end
            sides 0 list-get _vals-side dup nil? if drop nil nil ret end pair 0 _find-letters let takes in
                takes nil? if nil nil ret end
                takes "" string-equal? takes string-length 6 > or if nil nil ret end
                list-new let out in
                    1 sides list-length range i in
                        sides i list-get _vals-side dup nil? if drop nil nil ret end pair 1 _find-letters dup nil? if drop nil nil ret end
                        out swap list-append drop
                    end
                    takes out "|" string-join
                    # (one that leaves nothing changes what it was given; a `str` it only keeps, as a setting)
                    dup "" string-equal? takes pair string-equal? sides 0 list-get _vals-side list-length 2 == and takes "l" string-equal? or not and if 2drop nil nil end
                end
            end
        end
    end
end
compile-only

# What the word does itself that keeps it from being tried (nil: nothing).
[*, facts:any | asm:any] -> [* | why:any]
word _find-own-reason
    let fs asm in
        fs "syscalls" _nv-get let ss in
            ss list-length for k in
                ss k list-get 0 list-get let nr in
                    nr nil? if "a system call that is not known" ret end
                    # (mmap, munmap, brk, mremap, madvise)
                    " 9 11 12 25 28 " " " nr int>string string-append " " string-append string-contains? not if "system call " nr int>string string-append ret end
                end
            end
        end
        fs "holes" _nv-get let hs in hs list-length 0 > if hs 0 list-get 0 list-get ret end end
        # (each time something else)
        asm nil? not if
            asm "rdtsc" string-contains? asm "rdrand" string-contains? or asm "rdseed" string-contains? or if "it gives another value each time" ret end
        end
        nil
    end
end
compile-only

# why: the words of the list, and those they call, that may do harm, each
# with a reason; callers: who calls each; facts: what never.sl found of each.
[* | names:any] -> [*, why:any, callers:any | facts:any]
word _find-refused
    list-new map-new list-new map-new map-new let names todo callers bad why cache in
        names list-length for i in
            names i list-get let n in todo n list-append drop callers n list-new map-set drop end
        end
        0 let i in
            while i todo list-length < do
                todo i list-get 1 i+! let n in
                    n _find-trusted? if continue end
                    n _nv-def nil? if why n "it is not defined" map-set drop bad n list-append drop continue end
                    cache n _nv-facts let fs in
                        fs n _nv-def "handle" _nv-get ct-definition-asm not if drop nil end _find-own-reason let r in
                            r nil? not if why n r map-set drop bad n list-append drop end
                        end
                        fs "calls" _nv-get let cs in
                            cs list-length for k in
                                cs k list-get 0 list-get let c in
                                    callers c map-has? not if callers c list-new map-set drop todo c list-append drop end
                                    callers c _nv-get n list-append drop
                                end
                            end
                        end
                    end
                end
            end
        end
        0 let i in
            while i bad list-length < do
                bad i list-get 1 i+! let n in
                    callers n _nv-get let cs in
                        cs list-length for k in
                            cs k list-get let c in
                                why c map-has? not if why c n string-append-to map-set drop bad c list-append drop end
                            end
                        end
                    end
                end
            end
        end
        why callers cache
    end
end
compile-only

[* | name:any] -> [* | why:any]
word string-append-to "it calls " swap string-append end
compile-only

# The library's directory: this file's import find.sl is in it.
[*] -> [* | dir:any]
word _find-library "find_main" _nv-def "source-origin" _nv-get source-origin-path _find-dir end
compile-only

[* | path:any] -> [* | dir:any]
word _find-dir
    "/" string-split let l in l 0 l list-length 1 - list-slice "/" string-join end
end
compile-only

# A file of the user's: not one of the library, nor of the libs/ next to it.
[*, path:any | library:any] -> [* | bool]
word _find-own?
    let path lib in
        path _find-dir let dir in
            dir lib string-equal? dir lib "/" string-append string-starts-with? or
            dir lib _find-dir "/libs" string-append string-equal? or not
        end
    end
end
compile-only

# How the word's file is imported ("" for the user's own: its name).
[*, path:any | own:any] -> [* | text:any]
word _find-module
    let path own in
        path "/" string-split list-last let file in
            path own _find-own? if file ret end
            " core.sl mem.sl io.sl " " " file string-append " " string-append string-contains? if "import stdlib.sl" ret end
            path "/libs/" string-contains? if "import libs/" else "import " end file string-append
        end
    end
end
compile-only

# For a line of find_rows.
[* | text:a] -> [* | text:a]
word _find-plain "\t" " " string-replace end
compile-only

# What an address and a length are in the file: a, cells and their count, in those of
# lists, s, a text, in the library's others, b, either, in the user's.
[*, path:any | own:any] -> [* | letter:any]
word _find-pair
    let path own in
        path own _find-own? if "b" ret end
        " arr.sl dyn_arr.sl " " " path "/" string-split list-last string-append " " string-append string-contains? if "a" else "s" end
    end
end
compile-only

# A word of the files whose words are tried in the middle of a program too.
[*, path:any | own:any] -> [* | bool]
word _find-basic?
    let path own in
        path own _find-own? if 1 ret end
        " core.sl math.sl str.sl float.sl arr.sl unicode.sl " " " path "/" string-split list-last string-append " " string-append string-contains?
    end
end
compile-only

# program.parsed: main searches.
[* | event:any] -> [*]
word _find-run
    "round" event-payload-get drop 1 == not if ret end
    _find-library ct-program-defs list-new map-new let own defs names rows in
        defs list-length for i in
            defs i list-get let d in
                d ct-def-name let n in
                    n ".sl:" string-contains? n "_" string-starts-with? or n "main" string-equal? or n "find_" string-starts-with? or n _find-outside? or n "free" string-ends-with? or n _find-stack-word? or if continue end
                    d "immediate" ct-def-flag? d "compile-only" ct-def-flag? or if continue end
                    n d _find-comment let effect about in
                        effect nil? if continue end
                        d ct-def-place dup nil? if drop "" else source-origin-path end let path in
                            effect path own _find-pair _find-shape let takes leaves in
                                takes nil? if continue end
                                path "/dyn_arr.sl" string-ends-with? if takes "l" "d" string-replace takes! leaves "l" "d" string-replace leaves! end
                                names n list-append drop
                                rows n
                                list-new n list-append takes list-append leaves list-append path own _find-module list-append effect _find-plain list-append about _find-plain list-append
                                path own _find-own? list-append path own _find-basic? list-append
                                map-set drop
                            end
                        end
                    end
                end
            end
        end
        names _find-refused let why callers facts in
            "[*] -> [* | status:int]\nword main\n    _find_these find_main\nend\n" list-new list-new let main lines addrs in
                names list-length for i in
                    names i list-get let n in
                        why n map-has? if continue end
                        # (a word that is a system call for memory)
                        facts n map-has? not if continue end facts n _nv-get "syscalls" _nv-get list-length 0 > if continue end
                        rows n _nv-get let row in
                            # (a word of the user's counts as one that is called often)
                            callers n _nv-get list-length row 6 list-get if 200 + end let used in
                                row 7 list-get let basic in
                                    lines row 0 6 list-slice used int>string list-append basic int>string list-append "\t" string-join list-append drop
                                end
                            end
                            addrs "&" n string-append " find_addr" string-append list-append drop
                        end
                    end
                end
                "main" "program-main" ct-definition-rename-by-name drop
                "[*] -> [*]\nword _find_these\n    " lines "\n" string-join _find-quote string-append " find_rows\n    " string-append addrs "\n    " string-join string-append
                "\n    " string-append ct-program-files "\n" string-join _find-quote string-append " find_files\nend\n" string-append main string-append ct-program-add-source
            end
        end
    end
end
compile-only

[* | text:any] -> [* | literal:any]
word _find-quote
    "\\" "\\\\" string-replace "\"" "\\\"" string-replace "\n" "\\n" string-replace "\t" "\\t" string-replace
    "\"" swap string-append "\"" string-append
end
compile-only

[*] -> [*]
word plugin-init
    "program.parsed" "_find-run" nil ct-event-subscribe drop
end
compile-only
