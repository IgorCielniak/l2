# meta/clean.sl - removes what the compiler wrote in its temp directory (--clean)
#
#   import meta/clean.sl
#
#   "build" "" clean_temp drop        # of every source
#   "build" "app" clean_temp drop     # app.sl's only
#
# Other files stay; the directory goes too when nothing is left in it.

import stdlib.sl
import ../lang/short_circuit.sl
import ../lang/is.sl
import str.sl
import fs.sl
import errno.sl

private
    # What a compile puts after a stem (the text from a dot on): 1 for .o and
    # .o.tmp, 2 for another, 0 for none.
    [* | suffix:str] -> [* | kind:int]
    word suffix-kind
        let a n in
            a n is? [".o" | ".o.tmp"] if 1 ret end
            a n is? [".ctrun.asm" | ".ctrun.o" | ".ctrun" | ".cfg.dot" | ".link_src" | ".lock" | ".asm"] if 2 ret end
            # (.partN.asm, .partN.o, .partN.out: the assembly in parts)
            a n ".part" starts_with? and-if n 5 > and-if a 5 + u8@ is? ['0'..'9'] end end not if 0 ret end
            5 let i in
                while i n < and-if a i + u8@ is? ['0'..'9'] end do 1 i+! end
                a i + n i - is? [".asm" | ".o" | ".out"] if 2 else 0 end
            end
        end
    end

    # Whether a compile wrote the file of that name: the build cache, repl.sl, or
    # a stem (that one, when it is not "") with a suffix of its own; STEM.o of
    # any stem only when STEM.asm is there too.
    [*, dir:str, stem:str | name:str] -> [* | bool]
    word written?
        let dir:str s sn a n in
            sn if a n s sn starts_with? and-if n sn > and-if a sn + n sn - suffix-kind 0 != end end ret end
            a n is? [".l2cache" | "repl.sl"] if 1 ret end
            n for i in
                a i + u8@ '.' == if
                    a i + n i - suffix-kind
                    match
                        [2] => 1 ret
                        [1] =>
                            a i ".asm" str_cat let b bn in
                                dir b bn path_join let p pn in p pn exists? p pn str_free end
                                b bn str_free ret
                            end
                        [_] =>
                    end
                end
            end
            0
        end
    end

    [*, path:str | err:Err] -> [*]
    word say-failed
        let path:str err in
            "[error] failed to remove " ewrite_buf path ewrite_buf ": " ewrite_buf err strerror eputs
        end
    end
end

# The files compiles wrote in the directory removed (of the source of that stem
# only, when it is not ""), and said how many: the exit status, 1 when one
# could not be.
[*, dir:str | stem:str] -> [* | status:int]
word clean_temp
    let dir:str stem:str in
        dir exists? not if
            "[info] " write_buf dir write_buf " does not exist: nothing to remove\n" write_buf 0 ret
        end
        dir listdir let dl err in
            err if dir err say-failed 1 ret end
            # (looked at before any goes: STEM.o asks for STEM.asm)
            dl dl_len halloc 0 0 let own removed cache in
                dl dl_len for i in own i + dir stem dl i dl_name written? u8! end
                dl dl_len for i in
                    own i + u8@ if
                        dir dl i dl_name path_join let p pn in
                            0 as Err let res in
                                # (a directory only when it is the build cache)
                                p pn is_symlink? not and-if p pn is_dir? end if
                                    dl i dl_name ".l2cache" streq if p pn rm_tree res! 1 cache! end
                                else p pn unlink res! 1 removed+! end
                                res if p pn res say-failed p pn str_free own hfree dl dl_free 1 ret end
                            end
                            p pn str_free
                        end
                    end
                end
                own hfree
                removed cache + dl dl_len == and-if dir rmdir 0 == end let gone in
                    removed cache or if
                        "[info] removed " write_buf
                        removed if
                            removed puti " file" write_buf removed 1 != if "s" write_buf end
                            cache if " and " write_buf end
                        end
                        cache if "the build cache" write_buf end
                        " from " write_buf dir write_buf
                        gone if ", and " write_buf dir write_buf ", left empty" write_buf end
                    else
                        "[info] nothing to remove in " write_buf dir write_buf
                        gone if ", an empty directory: removed" write_buf end
                    end
                    cr
                end
            end
            dl dl_free
        end
        0
    end
end
