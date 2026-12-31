# unused - a lint: a word of the program's own files that nothing uses
#
#   l2s -W unused app.sl
#
# A word nothing calls or names; a struct when none of its words, nor its
# name as a kind, is used.  Nothing is said of a word a macro, an enum or a
# variant made and named, of one with the tag "used" (ct-def-tag), nor of a
# library's, whose words are its users'.

import ../../core/core.sl

[* | defs:any] -> [*]
word run
    own-names struct-names map-new
    let defs names dotted structs told in
        defs list-length for i in
            defs i list-get dup ct-def-name
            let h name in
                name structs struct-of let s in
                    s nil? if
                        h name names word-used? not if
                            "unused" "'" name string-append "' is never used" string-append h ct-lint-warn
                        end
                    elif told s map-has? not if
                        # (once, at its first word, which is placed at its name)
                        told s 1 map-set drop
                        names s count 1 > dotted s map-has? or h ct-def-reached? or not if names dotted h s struct-unused end
                    end
                end
            end
        end
    end
end
compile-only

[*] -> [* | map:any]
word struct-names
    map-new let m in
        ct-program-types let ts in
            ts list-length for i in
                ts i list-get let t in
                    "struct cstruct cunion" " " string-split t "form" map-get drop list-find nip if m t "name" map-get drop 1 map-set drop end
                end
            end
        end
        m
    end
end
compile-only

# How many times each name is in the program's own files, and what is
# before a dot in one.
[*] -> [*, names:any | dotted:any]
word own-names
    ct-program-files map-new map-new
    let files names dotted in
        files list-length for i in
            files i list-get dup "/stdlib/" string-contains? over "<" string-starts-with? or if drop else
                ct-file-words dup map-keys
                let counts keys in
                    keys list-length for k in
                        keys k list-get let name in
                            names name names name count counts name count + map-set drop
                            name prefixes let ps in
                                ps list-length for j in dotted ps j list-get 1 map-set drop end
                            end
                        end
                    end
                end
            end
        end
        names dotted
    end
end
compile-only

[*, map:any | name:any] -> [* | n:int]
word count map-get not if drop 0 end end
compile-only

# What is before each dot of the name.
[* | name:any] -> [* | list:any]
word prefixes
    dup "." string-contains? not if drop list-new ret end
    "." string-split list-new ""
    let parts out so in
        parts list-length 1 - for i in
            i 0 > if so "." string-append so! end
            so parts i list-get string-append so!
            out so list-append drop
        end
        out
    end
end
compile-only

# The struct the word is one of (NAME.FIELD, NAME.size); nil: none.
[*, name:any | structs:any] -> [* | struct:any]
word struct-of
    swap prefixes let structs ps in
        ps list-length for i in
            ps i list-get let s in structs s map-has? if s ret end end
        end
        nil
    end
end
compile-only

[*, h:any, name:any | names:any] -> [* | bool]
word word-used?
    let h name names in
        name "main" string-equal? if 1 ret end
        # (its callers run while the program is compiled)
        h "immediate" ct-def-flag? if 1 ret end
        h "compile-only" ct-def-flag? if h "implicit-compile-only" ct-def-flag? not if 1 ret end end
        names name count 1 > if 1 ret end
        h ct-def-callers let cs in
            cs list-length for i in cs i list-get ct-def-name name string-equal? not if 1 ret end end
        end
        h ct-def-reached? if 1 ret end
        h ct-tags-of "used" map-has? if 1 ret end
        h ct-def-made-by dup nil? if drop 0 else "named?" map-get drop not end
    end
end
compile-only

[*, names:any, dotted:any, h:any | name:any] -> [*]
word struct-unused
    let names dotted h name in
        h ct-def-place let place in
            # (not a C header's, whose name is not written here)
            place nil? if ret end
            place ct-source-token let written in
                name written string-ends-with? not if ret end
                # (a private one, or one of a file imported as a name)
                names written count 1 > dotted written map-has? or if ret end
            end
            "unused" "struct '" name string-append "' is never used" string-append
            place "length" name string-length map-set ct-lint-warn
        end
    end
end
compile-only

[*] -> [*]
word plugin-init "unused" "run" ct-lint-define end
compile-only
