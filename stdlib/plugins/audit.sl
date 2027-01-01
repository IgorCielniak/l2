# audit - what the words of some files can reach outside of the program: the plugin of
# `l2 audit` and `l2 update`
#
#   l2s -p audit=DIR app.sl --check
#
# Prints, for the words in the files under DIR, lines with tabs between their parts:
#
#   def FILE LINE NAME EFFECT KIND       each word, type of definition: word, :asm, const ...
#   reach WHEN WHAT FILE LINE NAME WAY   a word that gets to WHAT; WHEN: run, or compile for one that
#                                        runs while the program is compiled; WAY: the words between
#                                        and what the last one does, ` > ` between them
#   file FILE                            a file of theirs that the program imports
#   use NAME FILE BY LINE WORD           a word of theirs that a word in a file outside names, the first that
#                                        does.  Outside is also another folder in DIR
#
# WHAT is one of files, changes files, network, programs, processes, system, C, unknown (a system
# call whose number is made while the program runs) and environment.
#
# Every call is followed, whether the program gets to it or not, also to the words whose
# address is taken and into the library.  A word that runs what it is given (a quotation, an address)
# is not charged with that: the one who gives it is.

import ../core/core.sl
import ../lang/ct_store.sl
import ../lang/short_circuit.sl

[*, n:int | list:any] -> [* | bool]
word _audit-listed swap int>string " " swap string-append " " string-append string-contains? end
compile-only

# The kinds of things by the numbers of the system calls (x86-64); the other ones stay in the program:
# memory, time, threads, what is open already.
[* | nr:int] -> [* | what:any]
word _audit-class
    let n in
        n " 2 4 6 21 78 80 89 191 192 194 195 217 254 257 262 267 269 332 437 439 " _audit-listed if "files" ret end
        n " 76 82 83 84 85 86 87 88 90 92 94 132 133 188 189 197 198 235 258 259 260 261 263 264 265 266 268 280 316 452 " _audit-listed if "changes files" ret end
        n " 41 42 43 44 45 46 47 49 50 288 299 307 " _audit-listed if "network" ret end
        n " 59 322 " _audit-listed if "programs" ret end
        n " 62 101 129 200 234 297 310 311 424 434 438 " _audit-listed if "processes" ret end
        n " 103 105 106 113 114 116 117 119 122 123 126 155 161 163 164 165 166 167 168 169 170 171 172 173 175 176 179 246 248 249 250 272 298 304 308 313 320 321 428 429 430 431 432 433 442 " _audit-listed if "system" ret end
        n 425 == if "unknown" ret end       # io_uring: what it does is said in memory
        nil
    end
end
compile-only


# ---------------------------------------------------------------------------
#  What one definition does by itself
# ---------------------------------------------------------------------------

# The names of the system calls by their numbers: linux.sl's syscall.NAME.num.
[* | defs:any] -> [* | names:any]
word _audit-numbered
    map-new let defs m in
        defs list-length for i in
            defs i list-get let d in
                d ct-def-name let name in
                    name "syscall." string-contains? name ".num" string-ends-with? and if
                        d ct-def-ops 0 list-get "data" map-get drop int>string
                        name "syscall." string-split 1 list-get ".num" "" string-replace
                        m -rot map-set drop
                    end
                end
            end
        end
        m
    end
end
compile-only

# One thing it does: [what, in words].
[*, acts:any, what:any | how:any] -> [*]
word _audit-act let acts what how in acts list-new what list-append how list-append list-append drop end end
compile-only

[*, acts:any, names:any | nr:any] -> [*]
word _audit-call-nr
    let acts names nr in
        nr nil? if acts "unknown" "a system call whose number is not written there" _audit-act ret end
        nr _audit-class dup nil? if drop ret end let what in
            acts what names nr int>string map-get if else drop "system call " nr int>string string-append end _audit-act
        end
    end
end
compile-only

# The number an instruction puts in rax: [found value]; nil: one not known.
[* | line:any] -> [*, value:any | found:bool]
word _audit-rax
    let line in
        line "xor eax, eax" string-equal? line "xor rax, rax" string-equal? or if 0 1 ret end
        line "mov eax, " string-starts-with? line "mov rax, " string-starts-with? or if
            line 9 line string-length string-slice string-strip try-string>int if else drop nil end 1 ret
        end
        line " rax, " string-contains? line " eax, " string-contains? or line "pop rax" string-equal? or if nil 1 else nil 0 end
    end
end
compile-only

# What an :asm body does by its system calls.
[*, acts:any, names:any | text:any] -> [*]
word _audit-asm
    nil let acts names text rax in
        text "syscall" string-contains? text "int 0x80" string-contains? or text "sysenter" string-contains? or not if ret end
        text "\n" string-split let lines in
            lines list-length for i in
                lines i list-get ";" string-split 0 list-get string-strip let line in
                    line "syscall" string-equal? if acts names rax _audit-call-nr nil rax!
                    elif line "int 0x80" string-equal? line "sysenter" string-equal? or if acts "unknown" "a system call by " line string-append _audit-act
                    else line _audit-rax if rax! else drop end end
                end
            end
        end
    end
end
compile-only

[*, ops:any | i:any] -> [* | value:any]
word _audit-number
    let ops i in
        i 0 < if nil ret end
        ops i list-get let op in
            op "op" map-get drop "literal" string-equal? not if nil ret end
            # (the text of a number, and of nothing else, is a number's)
            op "data" map-get drop repr try-string>int not if drop nil end
        end
    end
end
compile-only

# What the word does by itself and the words it calls or takes the address of.
[*, names:any | d:any] -> [*, acts:any | calls:any]
word _audit-look
    list-new list-new let names d acts calls in
        d ct-def-name "getenv" string-equal? if acts "environment" "getenv" _audit-act acts calls ret end
        d ct-def-asm dup nil? if drop else acts names rot _audit-asm acts calls ret end
        d ct-def-ops dup nil? if drop else let ops in
            ops list-length for i in
                ops i list-get let op in
                    op "op" map-get drop let what in
                        what "word" string-equal? what "word_ptr" string-equal? or if
                            op "data" map-get drop let name in
                                name "syscall" string-equal? if
                                    acts names
                                    # (N ARGC _linux_swap syscall, or ARGC N syscall)
                                    i 0 > if ops i 1 - list-get "data" map-get drop repr "\"_linux_swap\"" string-equal? else 0 end
                                    if ops i 3 - else ops i 1 - end _audit-number _audit-call-nr
                                elif name "ct-file-write" string-equal? if acts "changes files" name _audit-act
                                else calls name list-append drop end
                            end
                        end
                    end
                end
            end
        end end
        acts calls
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Ways
# ---------------------------------------------------------------------------

# All that the words get to, by name: {acts calls}.
[*, defs:any, byname:any | names:any] -> [* | seen:any]
word _audit-follow
    map-new list-new 0 let defs byname names seen todo i in
        defs list-length for k in todo defs k list-get ct-def-name list-append drop end
        while i todo list-length < do
            todo i list-get let name in
                1 i+!
                seen name map-has? not if
                    byname name map-get if
                        let d in
                            d ct-def-kind "extern" string-equal? if
                                list-new dup "C" name _audit-act list-new
                            else names d _audit-look end
                            let acts calls in
                                seen name map-new "acts" acts map-set "calls" calls map-set map-set drop
                                calls list-length for k in todo calls k list-get list-append drop end
                            end
                        end
                    else
                        drop seen name map-new "acts" list-new map-set "calls" list-new map-set map-set drop
                    end
                end
            end
        end
        seen
    end
end
compile-only

# The words that call each, by name.
[* | seen:any] -> [* | callers:any]
word _audit-callers
    map-new let seen m in
        seen map-keys let names in
            names list-length for i in
                names i list-get let name in
                    seen name map-get drop "calls" map-get drop let calls in
                        calls list-length for k in
                            m calls k list-get map-get if name list-append drop
                            else drop m calls k list-get list-new name list-append map-set drop end
                        end
                    end
                end
            end
        end
        m
    end
end
compile-only

# For each word that gets to `what`, the shortest way: [next word or nil, how].
[*, seen:any, callers:any | what:any] -> [* | next:any]
word _audit-ways
    map-new list-new 0 let seen callers what next todo i in
        seen map-keys let names in
            names list-length for k in
                names k list-get let name in
                    seen name map-get drop "acts" map-get drop let acts in
                        acts list-length for a in
                            acts a list-get 0 list-get what string-equal? next name map-has? not and if
                                next name list-new nil list-append acts a list-get 1 list-get list-append map-set drop
                                todo name list-append drop
                            end
                        end
                    end
                end
            end
        end
        while i todo list-length < do
            todo i list-get let name in
                1 i+!
                callers name map-get if let from in
                    from list-length for k in
                        next from k list-get map-has? not if
                            next from k list-get list-new name list-append nil list-append map-set drop
                            todo from k list-get list-append drop
                        end
                    end
                end else drop end
            end
        end
        next
    end
end
compile-only

# The way in words: `file_read > openat`.
[*, next:any | name:any] -> [* | way:any]
word _audit-way
    "" let next name way in
        begin
            next name map-get drop let step in
                step 0 list-get nil? if
                    # (a C function does nothing but itself)
                    step 1 list-get name string-equal? way "" string-equal? not and if way 0 way string-length 3 - string-slice
                    else way step 1 list-get string-append end ret
                end
                step 0 list-get name!
                way name string-append " > " string-append way!
            end
        again
    end
end
compile-only

# ---------------------------------------------------------------------------
#  The report
# ---------------------------------------------------------------------------

[* | parts:any] -> [*]
word _audit-line "\t" string-join puts end
compile-only

[* | d:any] -> [*, file:any | line:any]
word _audit-place
    ct-def-place dup nil? if drop "" "0" ret end
    let p in p "path" map-get not if drop "" end p "start_line" map-get if int>string else drop "0" end end
end
compile-only

[* | d:any] -> [* | bool]
word _audit-compiled? let d in d "compile-only" ct-def-flag? d "immediate" ct-def-flag? or end end
compile-only

[* | event:any] -> [*]
word _audit-run
    drop "audit:dir" ct-store-get drop ct-program-defs list-new map-new let dir defs theirs byname in
        defs list-length for i in
            defs i list-get let d in
                byname d ct-def-name d map-set drop
                d _audit-place drop dir string-starts-with? if theirs d list-append drop end
            end
        end
        ct-program-files let files in
            files list-length for i in
                files i list-get dir string-starts-with? if list-new "file" list-append files i list-get list-append _audit-line end
            end
        end
        theirs list-length for i in
            theirs i list-get let d in
                list-new "def" list-append d _audit-place let file line in file list-append line list-append end
                d ct-def-name list-append d ct-def-name ct-def-kinds dup nil? if drop "" end list-append
                d ct-def-kind dup nil? if drop "" end d _audit-compiled? if "," string-append end list-append _audit-line
            end
        end
        theirs byname defs _audit-numbered _audit-follow dup _audit-callers let seen callers in
            "files\tchanges files\tnetwork\tprograms\tprocesses\tsystem\tC\tenvironment\tunknown" "\t" string-split let kinds in
                kinds list-length for k in
                    kinds k list-get let what in
                        seen callers what _audit-ways let next in
                            theirs list-length for i in
                                theirs i list-get let d in
                                    next d ct-def-name map-has? if
                                        list-new "reach" list-append d _audit-compiled? if "compile" else "run" end list-append what list-append
                                        d _audit-place let file line in file list-append line list-append end
                                        d ct-def-name list-append next d ct-def-name _audit-way list-append _audit-line
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        defs dir byname _audit-uses
    end
end
compile-only

# The folder in DIR the file is in: "" when it is not in DIR.
[*, file:any | dir:any] -> [* | name:any]
word _audit-part
    let file dir in
        file dir string-starts-with? not if "" ret end
        file dir string-length file string-length string-slice "/" string-split 0 list-get
    end
end
compile-only

# The words of theirs that files outside name.
[*, defs:any, dir:any | byname:any] -> [*]
word _audit-uses
    map-new let defs dir byname told in
        defs list-length for i in
            defs i list-get let d in
                d _audit-place let by line in
                    d ct-def-callees let calls in
                        calls list-length for k in
                            calls k list-get let c in
                                c _audit-place drop let of in
                                    of dir _audit-part let part in
                                        part "" string-equal? part by dir _audit-part string-equal? or told c ct-def-name map-has? or not if
                                            told c ct-def-name 1 map-set drop
                                            list-new "use" list-append c ct-def-name list-append of list-append by list-append line list-append d ct-def-name list-append _audit-line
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
compile-only

[*] -> [*]
word plugin-init
    ct-plugin-arg dup nil? if drop "[audit] the folder is missing: -p audit=DIR" ct-parser-error ret end
    "audit:dir" swap ct-store-set
    "program.checked" "_audit-run" nil ct-event-subscribe drop
end
compile-only
