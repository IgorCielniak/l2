# unused-import - a lint: an import nothing of which is used in the file
#
#   l2s -W unused-import app.sl
#
# Of the files the import reads (it and what it imports) the file names no
# word, struct or enum.  A file that defines none itself is there for its
# imports: nothing is said of it, nor of the import of a file of the program's
# with a `preserve` word, which is there for who links it, nor of one that
# another file of the program's needs: that names a word of it and does not
# import it itself (a big program's main file imports all its parts), nor of
# the import of a file that defines marks (ct-modifier-define), which no word
# names.

import ../../core/core.sl
import ../../lang/short_circuit.sl

[* | defs:any] -> [*]
word run
    drop
    ct-program-imports defined-names kept-files map-new own-files map-new
    let imports names kept words own marks in
        imports imports-of let edges in
            imports list-length for i in
                imports i list-get let g in
                    g "own?" map-get drop g "resolved" map-get drop nil? not and if
                        g "file" map-get drop
                        let f in
                            names f map-has? not if continue end
                            words f map-has? not if words f f ct-file-words map-set drop end
                            marks g "resolved" map-get drop makes-marks? if continue end
                            edges g "resolved" map-get drop reached
                            let files in files words f map-get drop names import-used? files kept any-in? or
                                or-if edges files names words own needed-elsewhere? end
                            end not if
                                "unused-import"
                                "nothing that the import of '" g "path" map-get drop string-append
                                "' defines is used in this file" string-append
                                g map-clone "length" 6 map-set ct-lint-warn
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# The value added to the key's list.
[*, map:any, key:any | value:any] -> [*]
word listed
    let m k v in
        m k map-get if v list-append drop else drop m k list-new v list-append map-set drop end
    end
end
compile-only

# The files each file imports.
[* | imports:any] -> [* | map:any]
word imports-of
    map-new let imports m in
        imports list-length for i in
            imports i list-get let g in
                g "resolved" map-get drop dup nil? if drop else m g "file" map-get drop rot listed end
            end
        end
        m
    end
end
compile-only

# The names of the words and types each file defines.
[*] -> [* | map:any]
word defined-names
    map-new let m in
        ct-program-defs let l in
            l list-length for i in
                l i list-get dup ct-def-name swap ct-def-place let name place in
                    place nil? not if
                        place "path" map-get if m swap name listed else drop end
                    end
                end
            end
        end
        ct-program-types let l in
            l list-length for i in
                l i list-get let t in
                    t "file" map-get drop dup nil? if drop else m swap t "name" map-get drop listed end
                end
            end
        end
        m
    end
end
compile-only

# The program's own files with a preserve word.
[*] -> [* | map:any]
word kept-files
    map-new let m in
        ct-program-defs let l in
            l list-length for i in
                l i list-get let h in
                    h "preserve" ct-def-flag? if
                        h ct-def-own? if m h ct-def-place "path" map-get drop 1 map-set drop end
                    end
                end
            end
        end
        m
    end
end
compile-only

# The file defines a mark (known: the answers for the files before, by file).
[*, known:any | file:any] -> [* | bool]
word makes-marks?
    let known f in
        known f map-get not if drop f ct-file-words "ct-modifier-define" map-has? known f 2 pick map-set drop end
    end
end
compile-only

[*, files:any | map:any] -> [* | bool]
word any-in?
    let files m in files list-length for i in m files i list-get map-has? if 1 ret end end 0 end
end
compile-only

# The file and those it imports, and they, and so on.
[*, edges:any | file:any] -> [* | files:any]
word reached
    list-new over list-append swap
    map-new swap 1 map-set 0
    let edges files seen i in
        while i files list-length < do
            edges files i list-get map-get if
                let l in
                    l list-length for k in
                        l k list-get let f in
                            seen f map-has? not if seen f 1 map-set drop files f list-append drop end
                        end
                    end
                end
            else drop end
            1 i+!
        end
        files
    end
end
compile-only

[* | list:any] -> [* | map:any]
word as-keys
    map-new let l m in l list-length for i in m l i list-get 1 map-set drop end m end
end
compile-only

# One of the names the files define is among the words.
[*, files:any, words:any | names:any] -> [* | bool]
word names-one?
    let files words names in
        files list-length for i in
            names files i list-get map-get if
                let l in l list-length for k in words l k list-get map-has? if 1 ret end end end
            else drop end
        end
        0
    end
end
compile-only

# The files define none, or a name of
# theirs is among the words.
[*, files:any, words:any | names:any] -> [* | bool]
word import-used?
    let files words names in
        files names any-in? not or-if files words names names-one? end
    end
end
compile-only

# A file of the program's that imports none of the files names a word they
# define (it may have them through the file with the import).
[*, edges:any, files:any, names:any, words:any | own:any] -> [* | bool]
word needed-elsewhere?
    let edges files names words own in
        files as-keys let theirs in
            own list-length for i in
                own i list-get let f in
                    theirs f map-has? if continue end
                    edges f map-get if as-keys files swap any-in? if continue end else drop end
                    words f map-has? not if words f f ct-file-words map-set drop end
                    files words f map-get drop names names-one? if 1 ret end
                end
            end
        end
        0
    end
end
compile-only

# The program's own files with a definition (code that was made may name a
# file that is none).
[*] -> [* | files:any]
word own-files
    map-new list-new map-new let seen files read in
        ct-program-files let l in
            l list-length for i in read l i list-get 1 map-set drop end
        end
        ct-program-defs let l in
            l list-length for i in
                l i list-get let h in
                    h ct-def-own? if
                        h ct-def-place "path" map-get drop let f in
                            seen f map-has? not read f map-has? and if seen f 1 map-set drop files f list-append drop end
                        end
                    end
                end
            end
        end
        files
    end
end
compile-only

[*] -> [*]
word plugin-init "unused-import" "run" ct-lint-define end
compile-only
