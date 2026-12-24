# unused-import - a lint: an import nothing of which is used in the file
#
#   l2s -W unused-import app.sl
#
# Of the files the import reads (it and what it imports) the file names no
# word, struct or enum.  A file that defines none itself is there for its
# imports: nothing is said of it, nor of the import of a file of the program's
# with a `preserve` word, which is there for who links it.

import ../../core.sl

#run [* | defs] -> [*]
word run
    drop
    ct-program-imports defined-names kept-files map-new
    let imports names kept words in
        imports imports-of let edges in
            imports list-length for i in
                imports i list-get let g in
                    g "own?" map-get drop g "resolved" map-get drop nil? not and if
                        g "file" map-get drop
                        let f in
                            names f map-has? not if continue end
                            words f map-has? not if words f f ct-file-words map-set drop end
                            edges g "resolved" map-get drop reached
                            let files in files words f map-get drop names import-used? files kept any-in? or end not if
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

#listed [*, map, key | value] -> [*]
# The value added to the key's list.
word listed
    let m k v in
        m k map-get if v list-append drop else drop m k list-new v list-append map-set drop end
    end
end
compile-only

#imports-of [* | imports] -> [* | map]
# The files each file imports.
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

#defined-names [*] -> [* | map]
# The names of the words and types each file defines.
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

#kept-files [*] -> [* | map]
# The program's own files with a preserve word.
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

#any-in? [*, files | map] -> [* | flag]
word any-in?
    let files m in files list-length for i in m files i list-get map-has? if 1 ret end end 0 end
end
compile-only

#reached [*, edges | file] -> [* | files]
# The file and those it imports, and they, and so on.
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
            i 1 + i!
        end
        files
    end
end
compile-only

#import-used? [*, files, words | names] -> [* | flag]
# One of the names the files define is among the words (or they define
# none).
word import-used?
    0 let files words names any in
        files list-length for i in
            names files i list-get map-get if
                let l in
                    l list-length for k in words l k list-get map-has? if 1 ret end end
                    1 any!
                end
            else drop end
        end
        any not
    end
end
compile-only

word plugin-init "unused-import" "run" ct-lint-define end
compile-only
