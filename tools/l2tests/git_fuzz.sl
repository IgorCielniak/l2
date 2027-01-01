# git_fuzz - reads damaged git repositories: MODE REPOSITORY SEED N makes the repository (a bare
# one) wrong N times, reads all of it each time by every way there is, and puts it back:
#   bytes    some bytes of one of its files are changed, or the file is cut
#   objects  an object that is a file of its own is another one, whole but with changes in it
#   packs    REPOSITORY.packs is made with a pack that is whole but has changes in its objects
#            and in what it says of their differences
# An error of git.sl's own, or a wrong answer, is what should come of it; the suite builds this
# with --check-memory and --check-overflow.  It prints 1 when some reads were refused and some
# were not, and nothing was left in the heap.

import stdlib.sl
import str.sl
import fmt.sl
import fs.sl
import hash.sl
import hma.sl
import rand.sl
import compress.sl
import lang/gvars.sl
import git.sl

sized_global rng_ 24
global refused
global fine

[* | int] -> [* | int]
word pick_ rng_ swap rng_below end

# An error that git.sl may give; another one ends the program.
[* | err:Err] -> [*]
word note
    dup as int 0 == if drop 1 fine+! ret end
    1 refused+!
    dup as int dup GIT_TOO_LARGE >= swap GIT_NO_REPOSITORY <= and
    # (a ref that is a folder's name, a path with a 0 in it or one that is too long)
    over as int is? [-20 | -21 | -22 | -36 | -40] or
    not if as int int>str eputs "no error of git.sl's" eputs 1 exit end
    drop
end

[* | who:GitPerson] -> [* | sum:int]
word person-sum let who:GitPerson in who.name@ adler32 who.email@ adler32 + who.time@ 1023 band + who.zone@ 1023 band + end end

[*, g:Git | id:GitId] -> [*]
word read-commit
    let g:Git id in
        g id git_commit let c:GitCommit err in
            err note
            err 0 == if
                c.author.addr as GitPerson person-sum c.committer.addr as GitPerson person-sum + c.message@ adler32 + c git_subject adler32 + c.encoding@ adler32 + drop
                c.parent_count@ for i in c i git_parent git_id_text str_free end
                c.tree@ git_id_text str_free
                c git_commit_free
            end
        end
    end
end

[*, g:Git | id:GitId] -> [*]
word read-tree
    let g:Git id in
        g id git_tree let t:GitTree err in
            err note
            err 0 == if
                t foreach let e:GitEntry in
                    e.name@ adler32 drop
                    g e.id@ git_stat let kind size err in err note kind size 2drop end
                    g id e.name@ git_entry let x:GitEntry err in err note err 0 == if x git_entry_free end end
                end end
                t git_tree_free
            end
        end
    end
end

[*, g:Git, id:GitId | path:str] -> [*]
word read-history
    let g:Git id path:str in
        g id path 200 git_log let ids:List(GitId) err in err note err 0 == if ids da_free end end
        g id path git_last_commits let ids:List(GitId) err in
            err note
            err 0 == if ids foreach let id in id if id git_id_text str_free end end end ids da_free end
        end
        g id path git_file let o:GitObject err in err note err 0 == if o git_data adler32 drop o git_object_free end end
    end
end

[*, g:Git, a:GitId|0 | b:GitId|0] -> [*]
word read-diff
    500 git_diff let c:GitChanges err in
        err note
        err 0 == if
            c foreach let x:GitChange in x.path@ adler32 drop x.old_id@ if x.old_id@ git_id_text str_free end end end
            c git_changes_free
        end
    end
end

# All that the repository has, as far as it can be read.
[* | path:str] -> [*]
word read-all
    git_open let g:Git err in
        err note
        err if ret end
        1048576 g.most!
        g git_head let name:str err in err note err 0 == if name str_free end end
        g "refs/" git_refs let refs:GitRefs err in
            err note
            err 0 == if
                refs foreach let r:GitRef in
                    g r.id@ read-commit
                    r.peeled@ if g r.peeled@ read-commit end
                    g r.id@ git_tag let t:GitTag err in
                        err note
                        err 0 == if t.message@ adler32 t.name@ adler32 + t.tagger.addr as GitPerson person-sum + drop g t.target@ read-tree t git_tag_free end
                    end
                end end
                refs git_refs_free
            end
        end
        8 for i in
            i match [0] => "HEAD" [1] => "main" [2] => "v1" [3] => "abcd" [4] => "side" [5] => "1234" [6] => "00000" [_] => "origin/main" end
            g -rot git_find let id err in
                err note
                err 0 == if
                    g id read-commit
                    g id read-tree
                    g id "" read-history
                    g id "dir" read-history
                    g id "dir/deep/file" read-history
                    g id "a.txt" read-history
                    g 0 as GitId id read-diff
                    g id "" 20 git_log let ids:List(GitId) err in
                        err note
                        err 0 == if
                            ids da_len for i in
                                g ids i da_get read-commit
                                i 0 > if g ids i da_get ids i 1 - da_get read-diff end
                            end
                            ids da_free
                        end
                    end
                end
            end
        end
        g git_close
    end
end

# Changes one to three bytes, most often near the start; now and then the text is cut.
[*, s:ptr | len:int] -> [* | len:int]
word damage
    let s n in
        n 0 == if 0 ret end
        1 3 pick_ + for
            n pick_ let at in
                3 pick_ 0 == if at 64 pick_ min at! end
                s at + 5 pick_ match [0] => 0 [1] => 255 [2] => s at + u8@ 1 8 pick_ shl bxor [3] => '0' 10 pick_ + [_] => 256 pick_ end u8!
            end
        end
        24 pick_ if n else n pick_ end
    end
end

[* | path:str] -> [*]
word chmod-writable 0o644 chmod ignore end

# All files of the repository that say something (strings of the heap).
global files

[*, path:str | type:int] -> [*]
word note-file
    let path:str type in
        type DT_REG == if
            path "/hooks/" contains? path ".sample" ends_with? or path "/description" ends_with? or path ".rev" ends_with? or not if
                files @ as List(str) path str_copy strlist_push files!
            end
        end
    end
end

# One file of the repository is damaged.
[* | repo:str] -> [*]
word wrong-bytes
    files @ as List(str) let repo:str all:List(str) in
        all all strlist_len pick_ strlist_get let path:str in
            path file_read if "cannot read a file" eputs 1 exit end let whole:str in
                whole str_copy let bad:str in
                    path chmod-writable
                    path bad.ptr bad damage file_write if "cannot write a file" eputs 1 exit end
                    bad str_free
                end
                repo read-all
                path whole file_write ignore
                whole str_free
            end
        end
    end
end

# "KIND SIZE", a 0 and the data, packed as the file of an object is.
[*, kind:str | data:str] -> [* | own z:str]
word loose-form
    let kind:str data:str in
        64 data.len + strbuf_new
        kind strbuf_append " " strbuf_append data.len strbuf_append_int 0 strbuf_append_char data strbuf_append
        dup strbuf_str zlib_compress let sb z:str in sb strbuf_free z end
    end
end

[*, repo:str | id:GitId] -> [* | own path:str]
word loose-path
    let repo:str id in
        64 repo.len + strbuf_new repo strbuf_append "/objects/" strbuf_append id git_id_append
        dup dup strbuf_len 38 - "/" strbuf_insert drop
        strbuf_detach
    end
end

# The ids of some objects that the last commits have: commits, trees and files.
global ids                      # 20 bytes and 4 of room each
global id-count
const ID_MOST 80

[* | i:int] -> [* | id:GitId]
word id-at 24 * ids @ + as GitId end

[* | id:GitId] -> [*]
word note-id
    let id in
        id-count @ ID_MOST >= if ret end
        id-count @ for i in i id-at id git_same? if ret end end
        id-count @ id-at id 20 memcpy 2drop
        1 id-count+!
    end
end

[*, g:Git, tree:GitId | level:int] -> [*]
word note-tree
    let g:Git tree level in
        tree note-id
        g tree git_tree if "no tree" eputs 1 exit end let t:GitTree in
            t foreach let e:GitEntry in
                e.kind@ GitKind.tree == level 0 > and if g e.id@ level 1 - note-tree
                elif e.kind@ GitKind.commit != if e.id@ note-id end
            end end
            t git_tree_free
        end
    end
end

[* | repo:str] -> [*]
word note-ids
    git_open if "no repository" eputs 1 exit end let g:Git in
        ID_MOST 24 * halloc ids!
        g "HEAD" git_find if "no HEAD" eputs 1 exit end let id in
            g id "" 12 git_log if "no history" eputs 1 exit end let log:List(GitId) in
                log foreach let c:GitId in
                    c note-id
                    g c git_commit if "no commit" eputs 1 exit end let commit:GitCommit in g commit.tree@ 2 note-tree commit git_commit_free end
                end end
                log da_free
            end
        end
        g git_close
    end
end

# A copy of the object's bytes, sometimes with changes, and its kind (sometimes another).
[*, g:Git, id:GitId | odds:int] -> [*, own data:str | kind:GitKind]
word some-data
    let g:Git id odds in
        g id git_object if "no object" eputs 1 exit end let o:GitObject in
            o git_data str_copy let data:str in
                data.ptr data.len odds pick_ 0 == if drop data damage end
                odds 8 * pick_ 0 == if 4 pick_ 1 + as GitKind else o.kind@ end
            end
            o git_object_free
        end
    end
end

# An object that is a file of its own is another one for once.
[* | repo:str] -> [*]
word wrong-object
    let repo:str in
        repo git_open if "no repository" eputs 1 exit end let g:Git in
            id-count @ pick_ id-at let id in
                g id 1 some-data let data:str kind in
                    repo id loose-path let path:str in
                        path file_read if "the object has no file" eputs 1 exit end let whole:str in
                            path chmod-writable
                            kind GitKind.name data loose-form let z:str in path z file_write ignore z str_free end
                            repo read-all
                            path whole file_write ignore
                            whole str_free
                        end
                        path str_free
                    end
                    data str_free
                end
            end
            g git_close
        end
    end
end

# A number of 7 bits a byte.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word append-varint
    let sb n in
        while n 127 > do sb n 127 band 128 bor strbuf_append_char drop n 7 shr n! end
        sb n strbuf_append_char
    end
end

# What makes the data of an object of base_len bytes: pieces of that one and new bytes.
[*, base_len:int | data:str] -> [* | own d:str]
word some-delta
    let base data:str in
        256 strbuf_new base append-varint data.len append-varint let sb in
            0 let at in
                while at data.len < do
                    5 pick_ 0 == base 0 > and if
                        # (a wrong piece, mostly of bytes that are there)
                        data.len at - 300 min base min 1 max pick_ 1 + let n in
                            sb 128 1 bor 2 bor 16 bor 32 bor strbuf_append_char
                            base n - 1 + 1 max pick_ 2 strbuf_append_le n 2 strbuf_append_le drop
                            n at+!
                        end
                    else
                        data.len at - 127 min let n in
                            sb n strbuf_append_char data.ptr at + n strbuf_append drop
                            n at+!
                        end
                    end
                end
            end
            sb strbuf_detach
        end
    end
end

# A pack of the objects noted, and its index, in the folder.
[*, g:Git | folder:str] -> [*]
word write-pack
    let g:Git folder:str in
        65536 strbuf_new "PACK\0\0\0\x02" strbuf_append id-count @ 4 strbuf_append_be
        ID_MOST cells halloc ID_MOST cells halloc 40 halloc let sb places sizes sum in
            id-count @ for i in
                g i id-at 12 some-data let data:str kind in
                    places i sb strbuf_len cell!
                    sizes i data.len cell!
                    i 0 > 3 pick_ and if
                        # (now and then the one it is made of comes later, or is itself)
                        30 pick_ if i pick_ else id-count @ pick_ let k in k i > if sizes k 100 cell! end k end end let base in
                            sizes base cell@ data some-delta let d:str in
                                6 pick_ 0 == if d damage d.len! end
                                base i < 2 pick_ and let near in
                                    sb near if 6 else 7 end 4 shl d.len 15 band bor d.len 15 > if 128 bor end strbuf_append_char drop
                                    d.len 15 > if sb d.len 4 shr append-varint drop end
                                    near if
                                        # (the first 7 bits come first, each part but the last one less)
                                        sb strbuf_len drop places i cell@ places base cell@ - let back in
                                            32 halloc 31 let b at in
                                                b at + back 127 band u8!
                                                begin
                                                    back 7 shr back!
                                                    back 0 == if break end
                                                    1 back-! 1 at-!
                                                    b at + back 127 band 128 bor u8!
                                                again
                                                sb b at + 32 at - strbuf_append drop
                                                b hfree
                                            end
                                        end
                                    else sb base id-at 20 strbuf_append drop end
                                end
                                d zlib_compress let z:str in sb z strbuf_append drop z str_free end
                                d str_free
                            end
                        end
                    else
                        sb kind as int 4 shl data.len 15 band bor data.len 15 > if 128 bor end strbuf_append_char drop
                        data.len 15 > if sb data.len 4 shr append-varint drop end
                        data zlib_compress let z:str in sb z strbuf_append drop z str_free end
                    end
                    data str_free
                end
            end
            sb strbuf_str sum sha1
            sb sum 20 strbuf_append drop
            folder "/objects/pack/pack-1.pack" str_cat let path:str in path sb strbuf_str file_write if "cannot write the pack" eputs 1 exit end path str_free end
            # the index: the ids in order
            sb strbuf_reset drop
            sb "\xfftOc\0\0\0\x02" strbuf_append drop
            id-count @ da_new as List(int) id-count @ for i in i da_push end
            q( let a b in a id-at b id-at 20 memcmp end ) da_sort_by let order:List(int) in
                256 for b in
                    sb 0 order foreach let i in i id-at u8@ b <= + end end 4 strbuf_append_be drop
                end
                order foreach let i in sb i id-at 20 strbuf_append drop end end
                id-count @ for sb 0 4 strbuf_append_be drop end
                order foreach let i in sb places i cell@ 40 pick_ 0 == if 7 + end 4 strbuf_append_be drop end end
                order da_free
            end
            sb sum 20 strbuf_append sum 20 strbuf_append drop
            folder "/objects/pack/pack-1.idx" str_cat let path:str in path sb strbuf_str file_write if "cannot write the index" eputs 1 exit end path str_free end
            sb strbuf_free places hfree sizes hfree sum hfree
        end
    end
end

[* | repo:str] -> [*]
word wrong-pack
    let repo:str in
        repo ".packs" str_cat let folder:str in
            repo git_open if "no repository" eputs 1 exit end let g:Git in
                g folder write-pack
                g git_close
            end
            folder read-all
            folder str_free
        end
    end
end

# The repository the packs are put in: HEAD, and nothing but them.
[* | repo:str] -> [*]
word make-pack-folder
    ".packs" str_cat let folder:str in
        folder "/objects/pack" str_cat let d:str in d mkdir_p ignore d str_free end
        folder "/refs" str_cat let d:str in d mkdir_p ignore d str_free end
        0 id-at git_id_text let hex:str in
            folder "/HEAD" str_cat let f:str in f hex file_write ignore f str_free end
            hex str_free
        end
        folder str_free
    end
end

word main
    1 argv@ dup strlen 2 argv@ dup strlen 3 argv@ dup strlen parse_int drop 4 argv@ dup strlen parse_int drop
    let mode:str repo:str seed rounds in
        strlist_new files!
        mode "bytes" streq if repo q( note-file ) walk ignore else repo note-ids end
        mode "packs" streq if repo make-pack-folder end
        depth halloc_count let cells before in
            rounds for i in
                rng_ seed i + xs64_init drop
                mode match
                    ["bytes"] => repo wrong-bytes
                    ["objects"] => repo wrong-object
                    [_] => repo wrong-pack
                end
                halloc_count before != if "round " ewrite_buf i int>str ewrite_buf ": something is left in the heap" eputs 1 exit end
                depth cells != if "round " ewrite_buf i int>str ewrite_buf ": something is left on the stack" eputs 1 exit end
            end
        end
        refused @ 0 > fine @ 0 > and puti cr
        "L2_FUZZ_COUNTS" getenv nip nip if refused @ puti " refused, " write_buf fine @ puti " read" puts end
    end
    0
end
