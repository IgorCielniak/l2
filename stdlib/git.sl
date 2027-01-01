# git - git repositories read from their files, without the git program
#
#   "/srv/project" git_open ?ret let g:Git in            # a work tree, or a bare repository
#       defer g git_close end
#       g "main" git_find ?ret let id:GitId in           # a branch, a tag, an id or its start
#           g id "" 50 git_log ?ret let ids in           # the last 50 commits, as `git log` has them
#               defer ids da_free end
#               ids foreach let id:GitId in
#                   g id git_commit ?ret let c:GitCommit in
#                       c.author.name@ puts  c git_subject puts
#                       c git_commit_free
#                   end
#               end end
#           end
#           g id "README.md" git_file ?ret let o:GitObject in
#               o git_data write_buf  o git_object_free
#           end
#       end
#   end
#
# It reads and never writes: refs (loose and packed), objects (loose, in packs, of
# alternates), commits, trees, tags, the history of all or of one path, what two trees have
# different, and for a folder which commit last changed each entry.
#
# An id is the address of 20 bytes (GitId).  One that git_find, git_log or git_last_commits
# leaves is good until git_close, one of a commit, a tree, a tag or a list as long as that.
# git_id_text writes it, git_same? compares two.
#
# What a word leaves is the caller's, and freed with the word its comment names; it may be
# freed after git_close too.  A Git and what it gave are for one thread at a time.
#
# A long history takes seconds: g.pause! sets a word that is called now and then meanwhile, which
# lets others run or says that it has been long enough.
#
# A file that is damaged, or was made to do harm, ends in an error.  As with git, an object
# that is whole but is not the one its id says is not noticed (that would need its SHA-1).
# The packs are mapped: a program that reads repositories others may cut short while it does
# calls map_guard (map_guard.sl) once.
#
# Not read: the index, SHA-256 repositories and reftable (git_open refuses both), and
# refs/replace and info/grafts, which put other commits in the place of some.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import hma.sl
import arena.sl
import dyn_arr.sl
import smap.sl
import errno.sl
import compress.sl
import map_guard.sl
import lang/enum.sl
import lang/is.sl
import lang/on_failure.sl
import lang/short_circuit.sl

const GIT_NO_REPOSITORY -1201   # there is no repository
const GIT_SHA256 -1202          # one with SHA-256 ids
const GIT_UNSUPPORTED -1203     # a format or an extension this library does not know
const GIT_NOT_FOUND -1204       # no such name, object or path
const GIT_AMBIGUOUS -1205       # more than one object's id starts so
const GIT_DAMAGED -1206         # a file does not hold together
const GIT_WRONG_KIND -1207      # an object of another kind than was asked for
const GIT_TOO_LARGE -1208       # an object of more than g.most bytes, or more trees than it is sensible to read
const GIT_STOPPED -1209         # g.pause said so

# The error in words, those of errno.sl too.
[* | err:Err] -> [* | text:str]
word git_error
    dup as int match
        [GIT_NO_REPOSITORY] => drop "not a git repository"
        [GIT_SHA256] => drop "a git repository with SHA-256 ids, which cannot be read"
        [GIT_UNSUPPORTED] => drop "a git repository of a format that is not known"
        [GIT_NOT_FOUND] => drop "not in the git repository"
        [GIT_AMBIGUOUS] => drop "more than one git object has an id that starts so"
        [GIT_DAMAGED] => drop "a damaged git repository"
        [GIT_WRONG_KIND] => drop "a git object of another kind"
        [GIT_TOO_LARGE] => drop "too large to be read from a git repository"
        [GIT_STOPPED] => drop "reading the git repository was stopped"
        [_] => strerror
    end
end

type GitId ptr                  # 20 bytes

enum GitKind commit 1 tree blob tag end

# An object's bytes.
struct GitObject
    field kind GitKind
    field data ptr
    field size int
    field id GitId
    field bytes_ u8 24          # the id's
    field refs_ int             # who has it: the caller, and the repository's cache
    field pack_ ptr             # where it was read
    field at_ int
end

# A pack's two files.
struct __GitPack
    field next __GitPack*
    field name str              # the path without .pack or .idx
    field at ptr                # the pack, mapped when something in it is read first
    field len int
    field idx ptr
    field idx_len int
    field count int
    field fan ptr               # 256 numbers: how many ids start with up to that byte
    field ids ptr               # the ids in order, each stride after the one before
    field stride int            # (24 in version 1: the offset, then the id)
    field offs ptr              # version 2: the offsets, and those of more than 31 bits
    field far ptr
    field far_count int
end

# A folder of objects: the repository's own, and its alternates.
struct __GitStore
    field next __GitStore*
    field path str
    field seen int              # when its pack folder was changed, as it was read last
end

# What a pack says in front of an object.
struct __GitHead
    field kind int              # a GitKind, 6 or 7: what it is different in from another one
    field size int
    field base int              # where that other one is
    field data int              # where the packed bytes are
end

# The entry of a tree that is being read.
struct __GitScan
    field p ptr
    field end_ ptr
    field mode int
    field name str
    field id ptr
end

# Ids, each with what belongs to it after it: found by the id.
struct __GitIds
    field room ptr              # the arena they are in
    field slots ptr
    field cap int
    field count int
end

struct Git
    field dir str               # the repository's folder; a work tree's own, when there are several
    field common str            # the folder with the objects and the branches
    field most int              # an object of more bytes is not read (GIT_TOO_LARGE)
    field pause ptr(arg:int -> stop:bool) # called after every 64 commits or folders of a long walk, 0: none
    field pause_arg int         # what it is given
    field steps_ int
    field stores_ __GitStore*
    field packs_ __GitPack*
    field loaded_ int
    field slots_ ptr            # the objects read last
    field held_ int             # how many bytes they are
    field hand_ int
    field unz_ ptr
    field delta_ ptr            # room for what a pack says is different
    field delta_room_ int
    field chain_ ptr
    field text_ ptr             # a strbuf for paths
    field head_ __GitHead
    field scan_ __GitScan
    field near_ u8 24           # an id on its way
    field room_ ptr
    field ids_ __GitIds*        # those that are good until git_close
    field shallow_ __GitIds*    # the commits whose parents are not here, or 0
    field graph_ ptr            # the commit-graph file, mapped
    field graph_len_ int
    field graph_count_ int      # how many commits it has (0: there is none)
    field graph_fan_ ptr
    field graph_ids_ ptr
    field graph_data_ ptr
    field graph_more_ ptr       # the parents after the second
    field graph_more_count_ int
end

const GIT_MOST 536870912        # g.most at first
const __G_SLOTS 2048
const __G_CACHE 33554432
const __G_CHAIN 5000            # the longest chain of differences
const __G_TEXT 65536            # the largest HEAD, .git file or ref
const __G_LIST 1073741824       # ... config or packed-refs

# ---------------------------------------------------------------------------
#  Ids
# ---------------------------------------------------------------------------

# Whether two ids are the same.
[*, a:GitId | b:GitId] -> [* | same:bool]
inline word git_same?
    let a b in
        a @ b @ == a 8 + @ b 8 + @ == and a 16 + u32@ b 16 + u32@ == and
    end
end

[*, to:ptr | from:ptr] -> [*]
inline word __g_copy
    let to from in
        to from @ ! to 8 + from 8 + @ ! to 16 + from 16 + u32@ u32!
    end
end

# The id's 40 characters at the end of the buffer.
[*, sb:ptr | id:GitId] -> [* | sb:ptr]
word git_id_append
    let sb id in
        sb 40 strbuf_reserve drop
        20 for i in
            id i + u8@ let b in
                sb b 4 shr hex_char strbuf_append_char b 15 band hex_char strbuf_append_char drop
            end
        end
        sb
    end
end

# The id's 40 characters (a new string).
[* | id:GitId] -> [* | own text:str]
word git_id_text 48 strbuf_new swap git_id_append strbuf_detach end

# The value of a hexadecimal digit, -1 for another character.
[* | c:int] -> [* | value:int]
inline word __g_digit
    let c in
        c '0' - 10 u< if c '0' - elif c 32 bor 'a' - 6 u< if c 32 bor 'a' - 10 + else -1 end
    end
end

# The id that n hexadecimal characters are the start of, the rest of it 0.
[*, a:ptr, n:int | out:ptr] -> [* | ok:bool]
word __g_unhex
    let a n out in
        out 24 memzero
        n for i in
            a i + u8@ __g_digit let d in
                d 0 < if 0 ret end
                out i 1 shr + dup u8@ d i 1 band if else 4 shl end bor u8!
            end
        end
        1
    end
end

[*, room:ptr | cap:int] -> [* | own t:__GitIds]
word __ids_new
    let room cap in
        __GitIds.size halloc let t:__GitIds in
            room t.room! cap t.cap! 0 t.count!
            cap cells halloc dup t.slots! cap cells memzero
            t
        end
    end
end

[* | t:ptr|0] -> [*]
word __ids_free
    dup 0 == if drop ret end
    let t:__GitIds in t.slots@ hfree t hfree end
end

# The place of the id: with its entry, or 0 where it would be.
[*, t:__GitIds | id:ptr] -> [* | slot:ptr]
word __ids_slot
    let t:__GitIds id in
        t.cap@ 1 - let mask in
            id @ mask band let i in
                begin
                    t.slots@ i cells + let slot in
                        slot @ 0 == or-if slot @ id git_same? end if slot ret end
                    end
                    i 1 + mask band i!
                again
            end
        end
    end
end

# The id's entry, 0 for none.
[*, t:__GitIds | id:ptr] -> [* | entry:ptr|0]
word __ids_find __ids_slot @ end

# The id's entry, of size bytes: the id in the first 24, and 0s in a new one.
[*, t:__GitIds, id:ptr | size:int] -> [*, entry:ptr | new:bool]
word __ids_entry
    let t:__GitIds id size in
        t id __ids_slot dup @ dup if nip 0 ret end drop
        let slot in
            t.room@ size arena_zalloc let e in
                e 0 == if "git: out of memory" die end
                e id __g_copy
                slot e !
                1 t.count+!
                t.count@ 2 * t.cap@ > if
                    t.slots@ t.cap@ let old n in
                        n 4 * t.cap!
                        n 4 * cells halloc dup t.slots! n 4 * cells memzero
                        n for i in old i cells + @ dup if t over __ids_slot swap ! else drop end end
                        old hfree
                    end
                end
                e 1
            end
        end
    end
end

# The id kept until git_close.
[*, g:Git | id:ptr] -> [* | id:GitId in g]
word __g_keep_id let g:Git id in g.ids_@ id 24 __ids_entry drop as GitId end end

# ---------------------------------------------------------------------------
#  Files
# ---------------------------------------------------------------------------

# What is in a plain file of at most most bytes.  (Nothing else is opened: a fifo would wait.)
[*, path:str | most:int] -> [*, own text:str | err:Err]
word __g_read
    let path:str most in
        path file_size ?ret most > if GIT_TOO_LARGE fail-ret end
        path is_file? not if EISDIR fail-ret end
        path file_read
    end
end

# The same, "" when there is no such file.
[*, path:str | most:int] -> [*, own text:str | err:Err]
word __g_read_if
    let path:str most in
        path exists? if path most __g_read ?ret else "" str_copy end 0
    end
end

# A file mapped (0 0 for an empty one).
[* | path:str] -> [*, at:ptr, len:int | err:Err]
word __g_map
    let path:str in
        path is_file? not if path exists? if GIT_DAMAGED else ENOENT end fail-ret end
        path O_RDONLY O_CLOEXEC bor 0 open_file ?ret let fd in
            defer fd close ignore end
            fd _fs_stat_buf syscall.fstat as Err ?ret
            _fs_stat_buf 48 + @ let n in
                n 0 <= if 0 as ptr 0 0 ret end
                0 n PROT_READ MAP_PRIVATE fd 0 mmap checked ?ret let at in
                    at n map_watch drop
                    at n 0
                end
            end
        end
    end
end

[*, at:ptr | len:int] -> [*]
word __g_unmap let at n in at if at map_unwatch at n munmap ignore end end end

# The text without what a line's end is made of.
[* | text:str] -> [* | text:str]
word __g_line while dup 0 > and-if 2dup + 1 - u8@ is? ['\n' | '\r'] end do 1 - end end

# ---------------------------------------------------------------------------
#  The config: what it says of the format
# ---------------------------------------------------------------------------

struct __GitFormat
    field version int
    field unknown int           # an extension this library does not know
    field new int               # one that version 0 has not
    field sha256 int
end

[*, f:__GitFormat, section:str, key:str | value:str] -> [* | err:Err]
word __cfg_take
    let f:__GitFormat section:str key:str value:str in
        section "core" streq and-if key "repositoryformatversion" streq end if
            value parse_int not if drop GIT_DAMAGED fail-ret end f.version!
        end
        section "extensions" streq if
            key match
                ["noop" | "partialclone" | "preciousobjects" | "worktreeconfig"] =>
                ["noop-v1" | "relativeworktrees"] => 1 f.new!
                ["objectformat"] =>
                    1 f.new!
                    value "sha256" streq if 1 f.sha256! elif value "sha1" streq not if 1 f.unknown! end
                ["refstorage"] => 1 f.new! value "files" streq not if 1 f.unknown! end
                [_] => 1 f.unknown!
            end
        end
        0
    end
end

# The value that starts at p put in the buffer: quotes, `\` and comments are git's.  Where the
# line ends, 0 when it is no value.
[*, p:ptr, e:ptr | sb:ptr] -> [* | p:ptr|0]
word __cfg_value
    0 0 let p e sb quoted solid in
        sb strbuf_reset drop
        while p e < do
            p u8@ 1 p+! let c in
                c '\n' == if quoted if 0 ret end break end
                c '\r' == and-if p e < and-if p u8@ '\n' == end end if continue end
                c '"' == if quoted not quoted! sb strbuf_len solid! continue end
                quoted not and-if c is? ['#' | ';'] end if
                    while p e < and-if p u8@ '\n' != end do 1 p+! end
                    continue
                end
                c '\\' == if
                    p e >= if 0 ret end
                    p u8@ 1 p+! match
                        ['\n'] => continue
                        ['n'] => '\n' c!
                        ['t'] => '\t' c!
                        ['b'] => 8 c!
                        ['"'] => '"' c!
                        ['\\'] => '\\' c!
                        [_] => 0 ret
                    end
                    sb c strbuf_append_char drop sb strbuf_len solid! continue
                end
                quoted not and-if c is? [' ' | '\t'] end if
                    sb strbuf_len if sb c strbuf_append_char drop end
                    continue
                end
                sb c strbuf_append_char drop sb strbuf_len solid!
            end
        end
        quoted if 0 ret end
        sb solid strbuf_truncate drop
        p
    end
end

# The name from p on (letters, digits, `-` and `.`), in lower case at the end of the buffer.
[*, p:ptr, e:ptr | sb:ptr] -> [* | p:ptr]
word __cfg_name
    let p e sb in
        while p e < and-if p u8@ dup is_alnum? swap is? ['-' | '.'] or end do
            sb p u8@ char_lower strbuf_append_char drop 1 p+!
        end
        p
    end
end

[*, text:str | f:__GitFormat] -> [* | err:Err]
word __cfg_read
    64 strbuf_new 64 strbuf_new 64 strbuf_new let text:str f:__GitFormat section key value in
        defer section strbuf_free key strbuf_free value strbuf_free end
        text.ptr text.ptr text.len + let p e in
            text "\xef\xbb\xbf" starts_with? if 3 p+! end
            while p e < do
                p u8@ let c in
                    c is_space? if 1 p+! continue end
                    c is? ['#' | ';'] if while p e < and-if p u8@ '\n' != end do 1 p+! end continue end
                    c '[' == if
                        p 1 + e section strbuf_reset __cfg_name p!
                        while p e < and-if p u8@ is? [' ' | '\t'] end do 1 p+! end
                        p e < and-if p u8@ '"' == end if
                            # (no section with a second name says anything of the format)
                            section " " strbuf_append drop 1 p+!
                            while p e < and-if p u8@ is? ['"' | '\n'] not end do
                                p u8@ '\\' == if 1 p+! end 1 p+!
                            end
                            1 p+!
                        end
                        p e >= or-if p u8@ ']' != end if GIT_DAMAGED fail-ret end
                        1 p+! continue
                    end
                    c is_alpha? not if GIT_DAMAGED fail-ret end
                    p e key strbuf_reset __cfg_name p!
                    while p e < and-if p u8@ is? [' ' | '\t'] end do 1 p+! end
                    value strbuf_reset drop
                    p e < and-if p u8@ '=' == end if
                        p 1 + e value __cfg_value dup 0 == if GIT_DAMAGED fail-ret end p!
                    elif p e < and-if p u8@ is? ['\n' | '\r' | '#' | ';'] not end if
                        GIT_DAMAGED fail-ret
                    end
                    f section strbuf_str key strbuf_str value strbuf_str __cfg_take ?ret
                end
            end
        end
        0
    end
end

# An error when the repository is of a format this library does not read.
[* | g:Git] -> [* | err:Err]
word __g_check_format
    let g:Git in
        g.common@ "config" path_join let path:str in
            defer path str_free end
            path __G_LIST __g_read_if ?ret let text:str in
                defer text str_free end
                __GitFormat.size halloc dup __GitFormat.size memzero as __GitFormat let f:__GitFormat in
                    defer f hfree end
                    text f __cfg_read ?ret
                    f.sha256@ if GIT_SHA256 fail-ret end
                    f.version@ 1 > if GIT_UNSUPPORTED fail-ret end
                    f.version@ 1 == if f.unknown@ else f.new@ end if GIT_UNSUPPORTED fail-ret end
                    0
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Packs
# ---------------------------------------------------------------------------

[* | p:__GitPack] -> [*]
word __g_pack_free
    let p:__GitPack in
        p.at@ p.len@ __g_unmap p.idx@ p.idx_len@ __g_unmap
        p.name@ str_free p hfree
    end
end

# The table of a pack's index looked at: whether it holds together.
[* | p:__GitPack] -> [* | ok:bool]
word __g_idx_ok?
    let p:__GitPack in
        p.idx_len@ 1024 40 + < if 0 ret end
        p.idx@ p.idx_len@ let at len in
            at be32@ 0xff744f63 == if
                at 4 + be32@ 2 != len 8 1024 + 40 + < or if 0 ret end
                at 8 + p.fan! 20 p.stride!
                p.fan@ 1020 + be32@ let n in
                    n p.count!
                    len 8 1024 + 40 + - n 28 * - let left in
                        left 0 < left 7 band or if 0 ret end
                        at 8 + 1024 + p.ids!
                        p.ids@ n 24 * + p.offs!
                        p.offs@ n 4 * + p.far! left 8 / p.far_count!
                    end
                end
            else
                at p.fan! 24 p.stride! at 1024 + 4 + p.ids! 0 as ptr p.offs!
                p.fan@ 1020 + be32@ dup p.count! 24 * 1024 + 40 + len != if 0 ret end
            end
            0 256 for i in
                p.fan@ i 4 * + be32@ swap over > if drop 0 ret end
            end
            drop
        end
        1
    end
end

# The pack whose files are PATH.idx and PATH.pack (path is taken) among the repository's.
# One that went away meanwhile is passed by.
[*, g:Git | own path:str] -> [* | err:Err]
word __g_pack_add
    let g:Git path:str in
        path ".idx" str_cat let file:str in
            defer file str_free end
            file __g_map let at len err in
                err if path str_free err as int ENOENT neg == if 0 ret end err fail-ret end
                __GitPack.size halloc dup __GitPack.size memzero as __GitPack let p:__GitPack in
                    path p.name! at p.idx! len p.idx_len!
                    p __g_idx_ok? not if p __g_pack_free GIT_DAMAGED fail-ret end
                    g.packs_@ p.next! p g.packs_!
                end
            end
        end
        0
    end
end

# The pack mapped, if it is not yet.
[* | p:__GitPack] -> [* | err:Err]
word __g_pack_open
    let p:__GitPack in
        p.at@ if 0 ret end
        p.name@ ".pack" str_cat let file:str in
            defer file str_free end
            file __g_map ?ret let at len in
                len 32 >= and-if
                    at be32@ 0x5041434b == at 4 + be32@ let version in version 2 == version 3 == or end and
                    at 8 + be32@ p.count@ == and
                    # (the index names the pack it is for)
                    at len + 20 - p.idx@ p.idx_len@ + 40 - git_same? and
                end if at p.at! len p.len!
                else at len __g_unmap GIT_DAMAGED fail-ret end
            end
        end
        0
    end
end

# The first place from lo up to hi whose id is not before this one.
[*, p:__GitPack, lo:int, hi:int | id:ptr] -> [* | i:int]
word __g_pack_low
    let p:__GitPack lo hi id in
        p.ids@ p.stride@ id be64@ let ids stride key in
            while lo hi < do
                lo hi + 1 shr let m in
                    ids m stride * + let e in
                        e be64@ let k in
                            k key == if e 8 + id 8 + 12 memcmp 0 < else k key u< end
                            if m 1 + lo! else m hi! end
                        end
                    end
                end
            end
        end
        lo
    end
end

# Where the ids with that first byte are: from, to.
[*, p:__GitPack | byte:int] -> [*, lo:int | hi:int]
inline word __g_pack_span
    let p:__GitPack b in
        b if p.fan@ b 1 - 4 * + be32@ else 0 end
        p.fan@ b 4 * + be32@
    end
end

# Where object i is in the pack, -2 for a place that cannot be.
[*, p:__GitPack | i:int] -> [* | at:int]
word __g_pack_place
    let p:__GitPack i in
        p.offs@ 0 == if p.ids@ i 24 * + 4 - be32@ ret end
        p.offs@ i 4 * + be32@ let at in
            at 0x80000000 < if at ret end
            at 0x7fffffff band at!
            at p.far_count@ >= if -2 ret end
            p.far@ at 8 * + be64@ as int dup 0 < if drop -2 end
        end
    end
end

# Where the object is in the pack, -1 when it is not in it.
[*, p:__GitPack | id:ptr] -> [* | at:int]
word __g_pack_find
    let p:__GitPack id in
        p p id u8@ __g_pack_span id __g_pack_low let i in
            i p.count@ < and-if p.ids@ i p.stride@ * + id git_same? end
            if p i __g_pack_place else -1 end
        end
    end
end

# The packs of all folders, those that came since the last look too.
[* | g:Git] -> [* | err:Err]
word __g_packs
    let g:Git in
        g.loaded_@ if 0 ret end
        g.stores_@ let s:__GitStore in
            while s do
                s.path@ "pack" path_join let dir:str in
                    defer dir str_free end
                    dir file_mtime_ns ignore s.seen!
                    dir listdir let names err in
                        defer names dl_free end
                        err as int ENOENT neg == if s.next@ s! continue end
                        err ?ret
                        names dl_len for i in
                            names i dl_name let name:str in
                                name ".idx" ends_with? not if continue end
                                dir name path_join let file:str in
                                    file.ptr file.len 4 - g.packs_@ let path:str p:__GitPack in
                                        while p and-if p.name@ path streq not end do p.next@ p! end
                                        p if file str_free
                                        else g path str_copy file str_free __g_pack_add ?ret end
                                    end
                                end
                            end
                        end
                    end
                end
                s.next@ s!
            end
        end
        1 g.loaded_! 0
    end
end

# Whether a pack folder has changed since: the packs are looked for again then.
[* | g:Git] -> [* | changed:bool]
word __g_changed?
    let g:Git in
        g.stores_@ let s:__GitStore in
            while s do
                s.path@ "pack" path_join let dir:str in
                    dir file_mtime_ns ignore dir str_free s.seen@ != if 0 g.loaded_! end
                end
                s.next@ s!
            end
        end
        g.loaded_@ not
    end
end

# The pack the object is in and where (0 0 for none).
[*, g:Git | id:ptr] -> [*, p:__GitPack|0, at:int | err:Err]
word __g_locate
    let g:Git id in
        g __g_packs ?ret
        0 as __GitPack g.packs_@ let before:__GitPack p:__GitPack in
            while p do
                p id __g_pack_find let at in
                    at -1 != if
                        p __g_pack_open let err in
                            err 0 == if
                                # (the next one is likely in the same pack)
                                before if p.next@ before.next! g.packs_@ p.next! p g.packs_! end
                                p at 0 ret
                            end
                            # (a pack that was just replaced by another)
                            err as int ENOENT neg != if err fail-ret end
                        end
                    end
                end
                p before! p.next@ p!
            end
        end
        0 as __GitPack 0 0
    end
end

# ---------------------------------------------------------------------------
#  Objects
# ---------------------------------------------------------------------------

# What the word leaves was the caller's: free it with git_object_free.
[*, g:Git, size:int | extra:int] -> [*, own o:GitObject | err:Err]
word __g_object_new
    let g:Git size extra in
        size g.most@ > if GIT_TOO_LARGE fail-ret end
        GitObject.size size + extra + _UNZLIB_ROOM + try_halloc as GitObject let o:GitObject in
            o 0 == if ENOMEM fail-ret end
            o GitObject.size memzero
            o GitObject.size + o.data! size o.size!
            1 o.refs_! o.bytes_.addr as GitId o.id!
            o 0
        end
    end
end

# Frees what git_object or git_file left.
[* | own o:GitObject] -> [*]
word git_object_free
    let o:GitObject in
        1 o.refs_-!
        o.refs_@ 0 == if o hfree end
    end
end

# The object's bytes as a text.
[* | o:GitObject] -> [* | text:str in o]
word git_data let o:GitObject in o.data@ o.size@ end end

[*, g:Git, pack:ptr | at:int] -> [* | slot:ptr]
inline word __g_slot
    let g:Git pack at in
        at dup 11 shr bxor pack as int 12 shr bxor __G_SLOTS 1 - band cells g.slots_@ +
    end
end

# The cache's hold on what is in the slot ends.
[*, g:Git | slot:ptr] -> [*]
word __g_forget
    let g:Git slot in
        slot @ as GitObject let o:GitObject in
            o 0 == if ret end
            0 slot swap !
            o.size@ GitObject.size + g.held_-!
            o git_object_free
        end
    end
end

# The object that was read there, when it is still in the cache.
[*, g:Git, pack:ptr | at:int] -> [* | own o:GitObject|0]
word __g_cached
    let g:Git pack at in
        g pack at __g_slot @ as GitObject let o:GitObject in
            o 0 == if 0 as GitObject ret end
            o.pack_@ pack == o.at_@ at == and if 1 o.refs_+! o else 0 as GitObject end
        end
    end
end

# Keeps the object for the next time, and gives up older ones when there are too many.
[*, g:Git | o:GitObject] -> [*]
word __g_cache
    let g:Git o:GitObject in
        o.size@ __G_CACHE 4 / > if ret end
        g o.pack_@ o.at_@ __g_slot let slot in
            g slot __g_forget
            slot o ! 1 o.refs_+!
            o.size@ GitObject.size + g.held_+!
        end
        while g.held_@ __G_CACHE > do
            g g.slots_@ g.hand_@ cells + __g_forget
            g.hand_@ 1 + __G_SLOTS 1 - band g.hand_!
        end
    end
end

# What the pack has in front of the object there, in g.head_.
[*, g:Git, p:__GitPack | at:int] -> [* | err:Err]
word __g_head
    let g:Git p:__GitPack at in
        p.at@ p.len@ 20 - 0 let pack end_ c in
            at 12 < at end_ >= or if GIT_DAMAGED fail-ret end
            pack at + u8@ c!
            c 4 shr 7 band g.head_.kind! 0 g.head_.base!
            c 15 band 4 at 1 + let size shift q in
                while c 128 band do
                    q end_ >= shift 56 > or if GIT_DAMAGED fail-ret end
                    pack q + u8@ c! 1 q+!
                    c 127 band shift shl size+! 7 shift+!
                end
                g.head_.kind@ match
                    [1..4] =>
                    [6] =>
                        q end_ >= if GIT_DAMAGED fail-ret end
                        pack q + u8@ c! 1 q+!
                        c 127 band let back in
                            while c 128 band do
                                q end_ >= back 0xffffffffffff > or if GIT_DAMAGED fail-ret end
                                pack q + u8@ c! 1 q+!
                                back 1 + 7 shl c 127 band bor back!
                            end
                            back 0 == back at > or if GIT_DAMAGED fail-ret end
                            at back - g.head_.base!
                        end
                    [7] =>
                        q 20 + end_ >= if GIT_DAMAGED fail-ret end
                        p pack q + __g_pack_find g.head_.base! 20 q+!
                        g.head_.base@ 0 < if GIT_DAMAGED fail-ret end
                    [_] => GIT_DAMAGED fail-ret
                end
                # (a byte of packed data never stands for more than 1032)
                end_ q - 1032 * 1024 + size < if GIT_DAMAGED fail-ret end
                size g.head_.size! q g.head_.data!
            end
        end
        0
    end
end

# A number as the differences have it, 7 bits a byte, -1 when it does not end before e.
[*, p:ptr | e:ptr] -> [*, n:int | p:ptr]
word __g_varint
    0 0 let p e n shift in
        begin
            p e >= shift 56 > or if -1 p ret end
            p u8@ 1 p+! let c in
                c 127 band shift shl n+! 7 shift+!
                c 128 band 0 == if break end
            end
        again
        n p
    end
end

# The object made of another one's bytes and what is different: parts of that one to copy
# and new bytes.  (Both outputs and inputs have room after them: short parts are copied 8
# bytes at a time.)
[*, base:ptr, base_len:int, p:ptr, e:ptr, out:ptr | out_len:int] -> [* | ok:bool]
word __g_patch
    dup 2 pick + let base bn p e out on oe in
        while p e < do
            p u8@ 1 p+! 0 0 let op from n in
                op 128 band if
                    op 1 band if p u8@ from! 1 p+! end
                    op 2 band if p u8@ 8 shl from+! 1 p+! end
                    op 4 band if p u8@ 16 shl from+! 1 p+! end
                    op 8 band if p u8@ 24 shl from+! 1 p+! end
                    op 16 band if p u8@ n! 1 p+! end
                    op 32 band if p u8@ 8 shl n+! 1 p+! end
                    op 64 band if p u8@ 16 shl n+! 1 p+! end
                    n 0 == if 0x10000 n! end
                    from n + bn > n oe out - > or p e > or if 0 ret end
                    base from + from!
                else
                    op n!
                    n 0 == n e p - > or n oe out - > or if 0 ret end
                    p from! n p+!
                end
                n 64 > if out from n memcpy 2drop
                else
                    0 begin
                        dup out + over from + @ !
                        8 + dup n >= if break end
                    again drop
                end
                n out+!
            end
        end
        out oe ==
    end
end

# The object that base is with the differences at that place of the pack (where, and how many
# bytes they are unpacked).
[*, g:Git, p:__GitPack, base:GitObject, data:int | size:int] -> [*, own o:GitObject | err:Err]
word __g_apply
    let g:Git p:__GitPack base:GitObject data size in
        size g.most@ > if GIT_TOO_LARGE fail-ret end
        size _UNZLIB_ROOM + g.delta_room_@ > if
            g.delta_@ hfree 0 as ptr g.delta_! 0 g.delta_room_!
            size _UNZLIB_ROOM + dup try_halloc dup 0 == if ENOMEM fail-ret end g.delta_! g.delta_room_!
        end
        g.delta_@ let d in
            g.unz_@ p.at@ data + p.len@ 20 - data - d size _unzlib nip not if GIT_DAMAGED fail-ret end
            d size + let e in
                d e __g_varint let from q in
                    from base.size@ != if GIT_DAMAGED fail-ret end
                    q e __g_varint let to r in
                        to 0 < if GIT_DAMAGED fail-ret end
                        # (four of them give at most 16 MB)
                        e r - 0x1000000 * to < if GIT_DAMAGED fail-ret end
                        g to 0 __g_object_new ?ret let o:GitObject in
                            base.data@ base.size@ r e o.data@ to __g_patch not if o git_object_free GIT_DAMAGED fail-ret end
                            base.kind@ o.kind!
                            o 0
                        end
                    end
                end
            end
        end
    end
end

# The object at that place of the pack.
[*, g:Git, p:__GitPack | at:int] -> [*, own o:GitObject | err:Err]
word __g_unpack
    0 0 0 as GitObject let g:Git p:__GitPack at n sum o:GitObject in
        begin
            g p at __g_cached o!
            o if break end
            g p at __g_head ?ret
            g.head_.base@ if
                n __G_CHAIN >= if GIT_DAMAGED fail-ret end
                g.chain_@ n 24 * + let link in
                    link at ! link 8 + g.head_.data@ ! link 16 + g.head_.size@ !
                end
                1 n+! g.head_.base@ at!
            else
                g g.head_.size@ 0 __g_object_new ?ret o!
                g.unz_@ p.at@ g.head_.data@ + p.len@ 20 - g.head_.data@ - o.data@ o.size@ _unzlib nip not if
                    o git_object_free GIT_DAMAGED fail-ret
                end
                g.head_.kind@ as GitKind o.kind! p o.pack_! at o.at_!
                g o __g_cache
                break
            end
        again
        while n 0 > do
            1 n-!
            g.chain_@ n 24 * + let link in
                g p o link 8 + @ link 16 + @ __g_apply
                o git_object_free
                ?ret o!
                # (a long chain of large ones takes for ever, and is nobody's history)
                o.size@ sum+!
                sum g.most@ 16 * > if o git_object_free GIT_TOO_LARGE fail-ret end
                p o.pack_! link @ o.at_!
                g o __g_cache
            end
        end
        o 0
    end
end

# The path of the object's own file in that folder (in g.text_).
[*, g:Git, s:__GitStore | id:ptr] -> [* | path:str]
word __g_loose_path
    let g:Git s:__GitStore id in
        g.text_@ strbuf_reset s.path@ strbuf_append "/" strbuf_append id as GitId git_id_append let sb in
            # (the first two characters are a folder's name)
            sb sb strbuf_len 38 - "/" strbuf_insert drop
            sb strbuf_str
        end
    end
end

# What an object's own file begins with, "blob 120" and a 0: the kind, the size and how many
# bytes that is (0: no such thing).
[*, a:ptr | n:int] -> [*, kind:GitKind, size:int | len:int]
word __g_loose_head
    let a n in
        a n 0 index_of_byte let z in
            z 0 > if
                a z ' ' cut_char let name:str size:str in
                    size.len 1 >= size.len 15 <= and and-if size.ptr u8@ is_digit? end if
                        size parse_int let bytes ok in
                            name match
                                ["commit"] => GitKind.commit
                                ["tree"] => GitKind.tree
                                ["blob"] => GitKind.blob
                                ["tag"] => GitKind.tag
                                [_] => 0 as GitKind
                            end
                            let kind in
                                ok kind as int 0 != and if kind bytes z 1 + ret end
                            end
                        end
                    end
                end
            end
        end
        0 as GitKind 0 0
    end
end

# The object from its own file.
[*, g:Git | id:ptr] -> [*, own o:GitObject | err:Err]
word __g_loose
    let g:Git id in
        g.stores_@ let s:__GitStore in
            while s do
                g s id __g_loose_path g.most@ __g_read let file:str err in
                    err 0 == if
                        defer file str_free end
                        64 _UNZLIB_ROOM + halloc let b in
                            g.unz_@ file b 64 _unzlib_first b swap __g_loose_head b hfree
                        end
                        let kind size head in
                            head 0 == file.len 1032 * 1024 + size < or if GIT_DAMAGED fail-ret end
                            g size head __g_object_new ?ret let o:GitObject in
                                g.unz_@ file o.data@ size head + _unzlib swap file.len == and not if
                                    o git_object_free GIT_DAMAGED fail-ret
                                end
                                head o.data+!
                                kind o.kind! id @ as int o.at_!
                                o 0 ret
                            end
                        end
                    end
                    err as int ENOENT neg != if err fail-ret end
                end
                s.next@ s!
            end
        end
        GIT_NOT_FOUND fail-ret
    end
end

# The object, GIT_NOT_FOUND when it is not in the packs known nor a file of its own.
[*, g:Git | id:ptr] -> [*, own o:GitObject | err:Err]
word __g_look
    let g:Git id in
        g id __g_locate ?ret let p:__GitPack at in
            p if g p at __g_unpack ?ret
            else
                g 0 as ptr id @ as int __g_cached let o:GitObject in
                    o if
                        o.id@ id git_same? if o 0 ret end
                        o git_object_free
                    end
                end
                g id __g_loose ?ret
            end
            let o:GitObject in
                o.bytes_.addr id __g_copy
                p 0 == if g o __g_cache end
                o 0
            end
        end
    end
end

# The object of that id: o.kind@, o.size@ and its bytes at o.data@ (git_data: as a text).
# They may be read only.  Free it with git_object_free.
[*, g:Git | id:GitId] -> [*, own o:GitObject | err:Err]
word git_object
    let g:Git id in
        g id __g_look let o err in
            err as int GIT_NOT_FOUND != if o err ret end
        end
        # (another program may have put it in a new pack)
        g __g_changed? if g id __g_look else GIT_NOT_FOUND fail-ret end
    end
end

# The kind and the size of what is at that place of the pack.
[*, g:Git, p:__GitPack | at:int] -> [*, kind:GitKind, size:int | err:Err]
word __g_pack_stat
    -1 0 let g:Git p:__GitPack at size n in
        begin
            g p at __g_head ?ret
            size 0 < if
                g.head_.base@ if
                    32 _UNZLIB_ROOM + halloc let b in
                        g.unz_@ p.at@ g.head_.data@ + p.len@ 20 - g.head_.data@ - b 32 _unzlib_first
                        b + let e in b e __g_varint e __g_varint drop size! drop end
                        b hfree
                    end
                    size 0 < if GIT_DAMAGED fail-ret end
                else g.head_.size@ size! end
            end
            g.head_.base@ 0 == if break end
            g.head_.base@ at!
            1 n+! n __G_CHAIN > if GIT_DAMAGED fail-ret end
        again
        g.head_.kind@ as GitKind size 0
    end
end

[*, g:Git | id:ptr] -> [*, kind:GitKind, size:int | err:Err]
word __g_look_stat
    let g:Git id in
        g id __g_locate ?ret let p:__GitPack at in
            p if g p at __g_pack_stat ret end
        end
        4096 halloc 64 _UNZLIB_ROOM + halloc g.stores_@ let buf b s:__GitStore in
            defer buf hfree b hfree end
            while s do
                g s id __g_loose_path buf 4096 file_read_into let n err in
                    err 0 == if
                        g.unz_@ buf n b 64 _unzlib_first b swap __g_loose_head let kind size head in
                            head 0 == if GIT_DAMAGED fail-ret end
                            kind size 0 ret
                        end
                    end
                    err as int ENOENT neg != if err fail-ret end
                end
                s.next@ s!
            end
        end
        GIT_NOT_FOUND fail-ret
    end
end

# The object's kind and how many bytes it has; only its first bytes are unpacked, so a large
# one takes no longer than a small one.
[*, g:Git | id:GitId] -> [*, kind:GitKind, size:int | err:Err]
word git_stat
    let g:Git id in
        g id __g_look_stat let kind size err in
            err as int GIT_NOT_FOUND != if kind size err ret end
        end
        g __g_changed? if g id __g_look_stat else GIT_NOT_FOUND fail-ret end
    end
end

# ---------------------------------------------------------------------------
#  Opening
# ---------------------------------------------------------------------------

# The folder of objects (path is taken) and, one after the other, its alternates.  One that is
# not there is left out, as git does.
[*, g:Git, own path:str | level:int] -> [* | err:Err]
word __g_store_add
    let g:Git path:str level in
        defer path str_free end
        level 5 > if GIT_DAMAGED fail-ret end
        path is_dir? not if 0 ret end
        path realpath ?ret let real:str in
            0 g.stores_@ let n s:__GitStore in
                while s do
                    s.path@ real streq if real str_free 0 ret end
                    1 n+! s.next@ s!
                end
                n 100 > if real str_free GIT_DAMAGED fail-ret end
            end
            __GitStore.size halloc as __GitStore let new:__GitStore in
                real new.path! 0 new.seen! 0 as __GitStore new.next!
                g.stores_@ let s:__GitStore in
                    s if while s.next@ do s.next@ s! end new s.next! else new g.stores_! end
                end
            end
            real "info/alternates" path_join let file:str in
                defer file str_free end
                file __G_TEXT __g_read_if ?ret let text:str in
                    defer text str_free end
                    text lines let all:List(str) in
                        defer all strlist_free end
                        all foreach let line:str in
                            line __g_line line!
                            line.len 0 == or-if line.ptr u8@ '#' == end if continue end
                            line.ptr u8@ '"' == and-if line.len 2 > end if
                                line.ptr 1 + line.len 2 - str_unescape not if str_free GIT_DAMAGED fail-ret end
                            else line str_copy end
                            let to:str in
                                g real to path_from to str_free level 1 + __g_store_add ?ret
                            end
                        end end
                    end
                end
            end
        end
        0
    end
end

# The path that a file of one line names after a start ("gitdir: "), from the folder on.
[*, folder:str, file:str | start:str] -> [*, own path:str | err:Err]
word __g_link
    let folder:str file:str start:str in
        file __G_TEXT __g_read ?ret let text:str in
            defer text str_free end
            text __g_line start strip_prefix not if 2drop GIT_DAMAGED fail-ret end
            let to:str in
                to.len 0 == if GIT_DAMAGED fail-ret end
                folder to path_from
            end
            0
        end
    end
end

# The folder with the repository that belongs to the path: PATH/.git, what a file of that
# name says, or the path itself.
[* | path:str] -> [*, own dir:str | err:Err]
word __g_dir
    let path:str in
        path ".git" path_join let inner:str in
            inner is_dir? if inner 0 ret end
            defer inner str_free end
            inner is_file? if path inner "gitdir: " __g_link ret end
            path str_copy 0
        end
    end
end

# The commit-graph file, which has what a walk needs of each commit.  One of a version not
# known is passed by; one that does not hold together is an error.
[* | g:Git] -> [* | err:Err]
word __g_graph_open
    let g:Git in
        g.common@ "objects/info/commit-graph" path_join let path:str in
            defer path str_free end
            path __g_map let at len err in
                err as int ENOENT neg == if 0 ret end
                err ?ret
                at g.graph_! len g.graph_len_!
                len 8 12 + 20 + < or-if at be32@ 0x43475048 != end if GIT_DAMAGED fail-ret end
                at 4 + u8@ 1 != at 5 + u8@ 1 != or at 7 + u8@ 0 != or if 0 ret end
                at 6 + u8@ let chunks in
                    chunks 1 + 12 * 8 + 20 + len > if GIT_DAMAGED fail-ret end
                    0 0 let ids_len data_len in
                        chunks for i in
                            at 8 + i 12 * + let e in
                                e 4 + be64@ as int e 16 + be64@ as int let from to in
                                    from 0 < to from < or to len 20 - > or if GIT_DAMAGED fail-ret end
                                    e be32@ match
                                        [0x4f494446] =>
                                            to from - 1024 != if GIT_DAMAGED fail-ret end
                                            at from + g.graph_fan_!
                                        [0x4f49444c] => at from + g.graph_ids_! to from - ids_len!
                                        [0x43444154] => at from + g.graph_data_! to from - data_len!
                                        [0x45444745] => at from + g.graph_more_! to from - 4 / g.graph_more_count_!
                                    end
                                end
                            end
                        end
                        g.graph_fan_@ 0 == g.graph_ids_@ 0 == or g.graph_data_@ 0 == or if GIT_DAMAGED fail-ret end
                        0 256 for i in
                            g.graph_fan_@ i 4 * + be32@ swap over > if drop GIT_DAMAGED fail-ret end
                        end
                        let n in
                            ids_len n 20 * != data_len n 36 * != or if GIT_DAMAGED fail-ret end
                            n g.graph_count_!
                        end
                    end
                end
            end
        end
        0
    end
end

# The commits whose parents were left out when the repository was fetched.
[* | g:Git] -> [* | err:Err]
word __g_shallow_read
    let g:Git in
        g.common@ "shallow" path_join let path:str in
            defer path str_free end
            path __G_LIST __g_read_if ?ret let text:str in
                defer text str_free end
                text.len 0 == if 0 ret end
                g.room_@ 64 __ids_new dup g.shallow_! let t in
                    text lines let all:List(str) in
                        defer all strlist_free end
                        all foreach let line:str in
                            line __g_line line!
                            line.len 0 == if continue end
                            line.len 40 != or-if line g.near_.addr __g_unhex not end if GIT_DAMAGED fail-ret end
                            t g.near_.addr 24 __ids_entry 2drop
                        end end
                    end
                end
            end
        end
        0
    end
end

# Ends the use of the repository; what was read from it and is the caller's stays.
[* | own g:Git] -> [*]
word git_close
    let g:Git in
        __G_SLOTS for i in g g.slots_@ i cells + __g_forget end
        g.packs_@ let p:__GitPack in while p do p.next@ p __g_pack_free p! end end
        g.stores_@ let s:__GitStore in while s do s.next@ s.path@ str_free s hfree s! end end
        g.graph_@ g.graph_len_@ __g_unmap
        g.ids_@ __ids_free g.shallow_@ __ids_free g.room_@ arena_free
        g.unz_@ _unzlib_free g.text_@ strbuf_free
        g.delta_@ hfree g.chain_@ hfree g.slots_@ hfree
        g.dir@ str_free g.common@ str_free
        g hfree
    end
end

# Opens the repository of a work tree's folder (the one with .git in it, folders above are not
# searched), or a bare one.  GIT_NO_REPOSITORY when there is none, GIT_SHA256 and
# GIT_UNSUPPORTED for one that cannot be read.  End its use with git_close.
[* | path:str] -> [*, own g:Git | err:Err]
word git_open
    __g_dir ?ret let dir:str in
        Git.size halloc dup Git.size memzero as Git let g:Git in
            dir g.dir! GIT_MOST g.most!
            4096 arena_new_heap g.room_!
            g.room_@ 64 __ids_new g.ids_!
            __G_SLOTS cells halloc dup g.slots_! __G_SLOTS cells memzero
            _unzlib_new g.unz_! 256 strbuf_new g.text_! __G_CHAIN 1 + 24 * halloc g.chain_!
            dir "commondir" exists_in? if
                dir "commondir" path_join let file:str in dir file "" __g_link file str_free end
            else dir str_copy 0 end
            let err in
                g.common!
                err 0 == and-if
                    dir "HEAD" exists_in? g.common@ "objects" path_join let o:str in o is_dir? o str_free end and
                    g.common@ "refs" path_join let r:str in r is_dir? r str_free end and not
                end if GIT_NO_REPOSITORY as Err err! end
                err 0 == if g __g_check_format err! end
                err 0 == if g g.common@ "objects" path_join 0 __g_store_add err! end
                err 0 == if g __g_shallow_read err! end
                # (what is left out is not in that file)
                err 0 == g.shallow_@ 0 == and if g __g_graph_open err! end
                err if g git_close err fail-ret end
            end
            g 0
        end
    end
end

# ---------------------------------------------------------------------------
#  Refs
# ---------------------------------------------------------------------------

# The name is one that git allows, so no path out of the repository either.
[* | name:str] -> [* | ok:bool]
word __g_name_ok?
    let name:str in
        name.len 0 == name.len 1024 > or if 0 ret end
        # (the character before; a name starts as after a `/`)
        '/' let last in
            name.len for i in
                name.ptr i + u8@ let c in
                    c 33 < c 127 == or c is? ['~' | '^' | ':' | '?' | '*' | '[' | '\\'] or if 0 ret end
                    c '.' == last is? ['/' | '.'] and if 0 ret end
                    c '/' == last '/' == and if 0 ret end
                    c '{' == last '@' == and if 0 ret end
                    c last!
                end
            end
            last is? ['/' | '.'] if 0 ret end
        end
        name ".lock" ends_with? name ".lock/" contains? or not
    end
end

# A name such as HEAD or ORIG_HEAD.
[* | name:str] -> [* | bool]
word __g_root_name?
    let name:str in
        name.len for i in name.ptr i + u8@ let c in c is_upper? c is? ['_' | '-'] or not if 0 ret end end end
        1
    end
end

# The name is a ref's that each work tree has for itself.
[* | name:str] -> [* | bool]
word __g_own_ref?
    let name:str in
        name "refs/" starts_with? not
        name "refs/bisect/" starts_with? or name "refs/worktree/" starts_with? or name "refs/rewritten/" starts_with? or
    end
end

# The next line of packed-refs with a ref: its id as it is there (40 characters), its name, and
# the id of what a tag stands for when the line after says so, else 0.
[*, p:ptr | e:ptr] -> [*, id:ptr, name:str, peeled:ptr|0, p:ptr | err:Err]
word __g_packed_next
    let p e in
        begin
            p e >= if 0 as ptr "" 0 as ptr p 0 ret end
            p e p - '\n' index_of_byte dup 0 < if drop e p - end let n in
                p p n + 1 + let at next in
                    next p!
                    at u8@ is? ['#' | '\n' | '\r'] n 0 == or if continue end
                    n 42 < or-if at 40 + u8@ ' ' != end if GIT_DAMAGED fail-ret end
                    at at 41 + n 41 - __g_line
                    p 41 + e <= and-if p u8@ '^' == end if
                        p 1 +
                        p e p - '\n' index_of_byte dup 0 < if drop e p - end p + 1 + p!
                    else 0 as ptr end
                    p 0 ret
                end
            end
        again
        # (the loop has no end but those)
        0 as ptr "" 0 as ptr p 0
    end
end

# The refs git keeps in one file ("" for none).
[* | g:Git] -> [*, own text:str | err:Err]
word __g_packed
    let g:Git in
        g.common@ "packed-refs" path_join let path:str in
            defer path str_free end
            path __G_LIST __g_read_if
        end
    end
end

# The ref's id put in g.near_, or what it points to as a name (own, "" when it is an id).
[*, g:Git | name:str] -> [*, own to:str | err:Err]
word __g_ref_once
    let g:Git name:str in
        name __g_own_ref? if g.dir@ else g.common@ end name path_join let path:str in
            defer path str_free end
            path is_file? if
                path __G_TEXT __g_read let text:str err in
                    err 0 == if
                        defer text str_free end
                        text "ref:" strip_prefix if
                            trim let to:str in
                                to __g_name_ok? not if GIT_DAMAGED fail-ret end
                                to str_copy 0 ret
                            end
                        end
                        __g_line trim let id:str in
                            id.len 40 != or-if id g.near_.addr __g_unhex not end if GIT_DAMAGED fail-ret end
                        end
                        "" str_copy 0 ret
                    end
                    # (it may have gone into packed-refs just now)
                    err as int ENOENT neg != if err fail-ret end
                end
            end
        end
        g __g_packed ?ret let text:str in
            defer text str_free end
            text.ptr dup text.len + let p e in
                begin
                    p e __g_packed_next ?ret let id at:str peeled next in
                        id 0 == if GIT_NOT_FOUND fail-ret end
                        at name streq if
                            id 40 g.near_.addr __g_unhex not if GIT_DAMAGED fail-ret end
                            "" str_copy 0 ret
                        end
                        next p!
                    end
                again
            end
        end
        "" str_copy 0
    end
end

# The ref's id put in g.near_, through those that only name another one.
[*, g:Git | name:str] -> [* | err:Err]
word __g_ref
    str_copy 0 let g:Git name:str level in
        begin
            g name __g_ref_once let to:str err in
                name str_free
                err ?ret
                to.len 0 == if to str_free 0 ret end
                to name!
            end
            1 level+!
            level 5 > if name str_free GIT_DAMAGED fail-ret end
        again
        0
    end
end

# The branch that is checked out, as "refs/heads/main" (a branch without a commit yet too), or
# "" when a commit is, without a branch.
[* | g:Git] -> [*, own name:str | err:Err]
word git_head
    "HEAD" __g_ref_once let name:str err in
        # (a repository has one)
        err as int GIT_NOT_FOUND == if GIT_DAMAGED fail-ret end
        name err
    end
end

# A name for a commit or something else.
struct GitRef
    field name str              # "refs/heads/main"
    field short str             # what comes after the prefix asked for
    field id GitId
    field peeled GitId          # what an annotated tag stands for, when packed-refs has it, else 0
    field target str            # the ref this one only points to, "" for most
end

struct GitRefs
    field list_ List(any)
    field room_ ptr
end

[* | refs:GitRefs] -> [* | n:int]
word git_refs_len GitRefs.list_@ da_len end

[*, refs:GitRefs | i:int] -> [* | r:GitRef in refs]
word git_ref_at swap GitRefs.list_@ swap da_get as GitRef end

each-with GitRefs git_refs_len git_ref_at

[* | own refs:GitRefs] -> [*]
word git_refs_free let refs:GitRefs in refs.list_@ da_free refs.room_@ arena_free refs hfree end end

# One more in the list.
[*, refs:GitRefs, name:str, prefix_len:int, id:ptr, peeled:ptr|0 | target:str] -> [*]
word __g_refs_add
    let refs:GitRefs name:str cut id peeled target:str in
        refs.room_@ let room in
            room GitRef.size 48 + arena_zalloc as GitRef let r:GitRef in
                room name arena_strdup r.name!
                r.name@ cut - swap cut + swap r.short!
                r GitRef.size + as GitId r.id! r.id@ id __g_copy
                peeled if r GitRef.size + 24 + as GitId r.peeled! r.peeled@ peeled __g_copy end
                room target arena_strdup r.target!
                refs.list_@ r da_push refs.list_!
            end
        end
    end
end

# Whether a ref of that name is looked for in base: a work tree beside the first one has a few
# in its own folder, all others are in the common one.
[*, g:Git, base:str | name:str] -> [* | bool]
word __g_refs_there?
    let g:Git base:str name:str in
        g.dir@ g.common@ streq if 1 ret end
        name __g_own_ref? base g.dir@ streq ==
    end
end

# The refs in files of their own, those in the folder NAME of base and in its folders, whose
# names have the prefix.
[*, g:Git, refs:GitRefs, base:str, name:str, prefix:str | level:int] -> [* | err:Err]
word __g_refs_folder
    let g:Git refs:GitRefs base:str name:str prefix:str level in
        level 100 > if GIT_DAMAGED fail-ret end
        base name path_join let dir:str in
            dir listdir dir str_free let names err in
                defer names dl_free end
                err as int is? [-2 | -20] if 0 ret end
                err ?ret
                names dl_len for i in
                    name "/" str_cat let start:str in start names i dl_name str_cat start str_free end
                    let full:str in
                        defer full str_free end
                        full __g_name_ok? not if continue end
                        names i dl_type let type in
                            type DT_UNKNOWN == if
                                base full path_join let path:str in
                                    path is_dir? path is_symlink? not and if DT_DIR else DT_REG end type!
                                    path str_free
                                end
                            end
                            type DT_DIR == if
                                # (the way to the prefix, or behind it)
                                full "/" str_cat let way:str in
                                    way prefix starts_with? prefix way starts_with? or
                                    g base way __g_refs_there? and way str_free
                                end
                                if g refs base full prefix level 1 + __g_refs_folder ?ret end
                                continue
                            end
                        end
                        full prefix starts_with? g base full __g_refs_there? and not if continue end
                        g full __g_ref_once let to:str failed in
                            # (gone since the folder was read)
                            failed as int GIT_NOT_FOUND == if continue end
                            failed ?ret
                            defer to str_free end
                            to.len if
                                # (one that points to nothing is none)
                                g to __g_ref let lost in
                                    lost as int GIT_NOT_FOUND == if continue end
                                    lost ?ret
                                end
                            end
                            refs full prefix.len g.near_.addr 0 as ptr to __g_refs_add
                        end
                    end
                end
            end
        end
        0
    end
end

# The refs whose names begin with the prefix, in order: "refs/heads/" for the branches,
# "refs/tags/" for the tags, "refs/" for all.  `foreach` gives a GitRef each time.  Free
# them with git_refs_free.
[*, g:Git | prefix:str] -> [*, own refs:GitRefs | err:Err]
word git_refs
    GitRefs.size halloc as GitRefs let g:Git prefix:str refs:GitRefs in
        16 da_new as List(any) refs.list_! 4096 arena_new_heap refs.room_!
        g refs g.common@ "refs" prefix 0 __g_refs_folder let err in
            err 0 == if g.dir@ g.common@ streq not if
                g refs g.dir@ "refs" prefix 0 __g_refs_folder err!
            end end
            err if refs git_refs_free err fail-ret end
        end
        g __g_packed let text:str failed in
            failed if refs git_refs_free failed fail-ret end
            defer text str_free end
            64 smap_new let seen:Map(str int) in
                defer seen smap_free end
                refs as GitRefs foreach let r:GitRef in seen r.name@ 1 smap_set seen! end end
                text.ptr dup text.len + let p e in
                    begin
                        p e __g_packed_next let id name:str peeled next err in
                            err if refs git_refs_free err fail-ret end
                            id 0 == if break end
                            next p!
                            name prefix starts_with? and-if seen name smap_contains? not end if
                                48 halloc let b in
                                    defer b hfree end
                                    id 40 b __g_unhex name __g_name_ok? and
                                    peeled if peeled 40 b 24 + __g_unhex and end
                                    not if refs git_refs_free GIT_DAMAGED fail-ret end
                                    refs name prefix.len b peeled if b 24 + else 0 as ptr end "" __g_refs_add
                                end
                            end
                        end
                    again
                end
            end
        end
        refs.list_@ q( let a:GitRef b:GitRef in a.name@ b.name@ strcmp end ) da_sort_by drop
        refs 0
    end
end

# Whether the id begins with the first n hexadecimal digits of start (whose others are 0).
[*, id:ptr, n:int | start:ptr] -> [* | bool]
word __g_starts?
    let id n start in
        id start n 1 shr memeq not if 0 ret end
        n 1 band not or-if id n 1 shr + u8@ 240 band start n 1 shr + u8@ == end
    end
end

# The one object whose id begins with those characters, in g.near_.
[*, g:Git | start:str] -> [* | err:Err]
word __g_short
    0 let g:Git start:str found in
        g __g_packs ?ret
        80 halloc let id in
            # (what is looked for, at 24 the one there is, and from 48 on the name of a file)
            defer id hfree end
            start id __g_unhex not if GIT_NOT_FOUND fail-ret end
            g.packs_@ let p:__GitPack in
                while p do
                    p p id u8@ __g_pack_span id __g_pack_low let i in
                        while i p.count@ < do
                            p.ids@ i p.stride@ * + let e in
                                e start.len id __g_starts? not if break end
                                found not if 1 found! id 24 + e __g_copy
                                elif e id 24 + git_same? not if GIT_AMBIGUOUS fail-ret end
                            end
                            1 i+!
                        end
                    end
                    p.next@ p!
                end
            end
            g.stores_@ let s:__GitStore in
                while s do
                    g s id __g_loose_path path_dir listdir let names err in
                        defer names dl_free end
                        err as int is? [0 | -2] not if err fail-ret end
                        names dl_len for i in
                            names i dl_name let name:str in
                                name.len 38 != if continue end
                                name id 49 + __g_unhex not if continue end
                                id 48 + let e in
                                    e id u8@ u8!
                                    e start.len id __g_starts? not if continue end
                                    found not if 1 found! id 24 + e __g_copy
                                    elif e id 24 + git_same? not if GIT_AMBIGUOUS fail-ret end
                                end
                            end
                        end
                    end
                    s.next@ s!
                end
            end
            found not if GIT_NOT_FOUND fail-ret end
            g.near_.addr id 24 + __g_copy
        end
        0
    end
end

# The id a name stands for: a branch, a tag ("v1.0", "tags/v1.0", "refs/tags/v1.0"), a remote's
# branch ("origin/main"), "HEAD" or "@", 40 hexadecimal characters, or the first ones of an id,
# 4 at least.  The names are tried in git's order.  An annotated tag's id is the tag's own:
# git_commit and git_tree take it too.  What git puts behind a name ("main~2", "v1^{}") is not
# read.  GIT_NOT_FOUND, or GIT_AMBIGUOUS for an id's start that several have.
[*, g:Git | name:str] -> [*, id:GitId in g | err:Err]
word git_find
    let g:Git name:str in
        name "@" streq if "HEAD" name! end
        name.len 40 == and-if name g.near_.addr __g_unhex end if g g.near_.addr __g_keep_id 0 ret end
        name __g_name_ok? not if GIT_NOT_FOUND fail-ret end
        6 for i in
            i match
                [0] => "" ""
                [1] => "refs/" ""
                [2] => "refs/tags/" ""
                [3] => "refs/heads/" ""
                [4] => "refs/remotes/" ""
                [_] => "refs/remotes/" "/HEAD"
            end
            let before:str after:str in
                # (beside HEAD and its like there are other files in the repository's folder)
                i 0 == and-if name "refs/" starts_with? not and-if name __g_root_name? not end end if continue end
                before name str_cat let start:str in
                    start after str_cat start str_free let full:str in
                        g full __g_ref full str_free let err in
                            err 0 == if g g.near_.addr __g_keep_id 0 ret end
                            err as int GIT_NOT_FOUND != if err fail-ret end
                        end
                    end
                end
            end
        end
        name.len 4 < name.len 40 > or if GIT_NOT_FOUND fail-ret end
        g name __g_short ?ret
        g g.near_.addr __g_keep_id 0
    end
end

# ---------------------------------------------------------------------------
#  Commits and tags
# ---------------------------------------------------------------------------

# Who made something, and when.
struct GitPerson
    field name str
    field email str
    field time int              # seconds since 1970
    field zone int              # minutes east of UTC there
end

# A commit; what it holds is good until git_commit_free.
struct GitCommit
    field id GitId
    field tree GitId
    field parent_count int      # the parents: git_parent (none where the history was cut off, as in git)
    field author GitPerson
    field committer GitPerson
    field encoding str          # the message's and the names' ("" is UTF-8); they are left as they are
    field message str
    field object_ GitObject*
end

# An annotated tag; what it holds is good until git_tag_free.
struct GitTag
    field id GitId
    field target GitId          # the object it is for, and its kind
    field target_kind GitKind
    field name str
    field tagger GitPerson      # (very old tags have none: no name, time 0)
    field message str
    field object_ GitObject*
end

# One step of a walk.
[* | g:Git] -> [* | err:Err]
word __g_step
    let g:Git in
        1 g.steps_+!
        g.pause@ let pause in
            pause if g.steps_@ 63 band 0 == if g.pause_arg@ pause call if GIT_STOPPED fail-ret end end end
        end
        0 as Err
    end
end

# The id behind the key at the start of a line put in out: where the next line is, 0 when it is
# another line.
[*, p:ptr, e:ptr, key:str | out:ptr] -> [* | next:ptr|0]
word __g_line_id
    let p e key:str out in
        key.len 41 + e p - > if 0 ret end
        p key.ptr key.len memeq not if 0 ret end
        p key.len + 40 out __g_unhex not if 0 ret end
        p key.len 40 + + dup u8@ '\n' == if 1 + else drop 0 end
    end
end

# A line of the head of a commit or a tag taken apart: its key, its value with the lines that
# go on with it, and where the next one is.  The key is "" at the empty line before the
# message, and at the end.
[*, p:ptr | e:ptr] -> [*, key:str, value:str | next:ptr]
word __g_field
    let p e in
        p e >= if "" "" e ret end
        p e p - '\n' index_of_byte dup 0 < if drop e p - end p + let end_ in
            end_ p == if "" "" p 1 + ret end
            p end_ p - ' ' cut_char let key:str value:str in
                while end_ 2 + e <= and-if end_ 1 + u8@ ' ' == end do
                    end_ 1 + let q in q e q - '\n' index_of_byte dup 0 < if drop e q - end q + end_! end
                end
                key value.len if value.ptr end_ over - else "" end end_ 1 + e min
            end
        end
    end
end

# The digits at the start of the text as a number (0 for one that is too large).
[* | text:str] -> [*, n:int | rest:str]
word __g_digits
    0 let t:str n in
        while t.len 0 > and-if t.ptr u8@ is_digit? end do
            n 0 >= if n 10 * t.ptr u8@ '0' - + n! n 0xffffffffffffff > if -1 n! end end
            1 t.ptr+! 1 t.len-!
        end
        n 0 max t
    end
end

# "NAME <MAIL> SECONDS ZONE" taken apart.
[*, line:str | who:GitPerson] -> [*]
word __g_person
    let line:str who:GitPerson in
        line '<' index_of_byte let open in
            open 0 < if line trim who.name! ret end
            line.ptr open trim who.name!
            line.ptr open 1 + + line.len open - 1 - let rest:str in
                rest dup 0 > if '>' index_of_byte else 2drop -1 end let shut in
                    shut 0 < if ret end
                    rest.ptr shut trim who.email!
                end
                rest '>' last_index_of_byte let last in
                    rest.ptr last 1 + + rest.len last - 1 - ltrim __g_digits ltrim let secs zone:str in
                        secs who.time!
                        zone.len 1 > and-if zone.ptr u8@ is? ['+' | '-'] end if
                            zone.ptr 1 + zone.len 1 - __g_digits 2drop let hhmm in
                                hhmm 9999 > if 0 hhmm! end
                                hhmm 100 / 60 * hhmm 100 % + zone.ptr u8@ '-' == if neg end who.zone!
                            end
                        end
                    end
                end
            end
        end
    end
end

# The object of that kind that the id stands for: of a tag what it is for, of a commit its
# tree.
[*, g:Git, id:ptr | want:GitKind] -> [*, own o:GitObject | err:Err]
word __g_peel
    let g:Git id want in
        g.near_.addr let near in
            near id __g_copy
            64 for
                g near as GitId git_object ?ret let o:GitObject in
                    o.kind@ want == if o 0 ret end
                    defer o git_object_free end
                    o.data@ dup o.size@ +
                    o.kind@ GitKind.tag == if "object "
                    elif o.kind@ GitKind.commit == want GitKind.tree == and if "tree "
                    else GIT_WRONG_KIND fail-ret end
                    near __g_line_id 0 == if GIT_DAMAGED fail-ret end
                end
            end
        end
        GIT_DAMAGED fail-ret
    end
end

# Frees what git_commit left.
[* | own c:GitCommit] -> [*]
word git_commit_free let c:GitCommit in c.object_@ git_object_free c hfree end end

# The commit of that id, or the one a tag is for.  Free it with git_commit_free.
[*, g:Git | id:GitId] -> [*, own c:GitCommit | err:Err]
word git_commit
    let g:Git id in
        g id GitKind.commit __g_peel ?ret let o:GitObject in
            defer on-failure o git_object_free end
            o.data@ dup o.size@ + 0 let p e n in
                # (the parents: 48 bytes each)
                p 46 + let q in
                    while q 48 + e <= and-if q "parent " drop 7 memeq end do 1 n+! 48 q+! end
                end
                GitCommit.size n 1 + 24 * + dup halloc dup rot memzero as GitCommit let c:GitCommit in
                    defer on-failure c hfree end
                    o c.object_! o.id@ c.id! n c.parent_count!
                    c GitCommit.size + as GitId c.tree!
                    p e "tree " c.tree@ __g_line_id p!
                    n for i in
                        p if p e "parent " c.tree@ i 1 + 24 * + __g_line_id p! end
                    end
                    p 0 == if GIT_DAMAGED fail-ret end
                    g.shallow_@ and-if g.shallow_@ o.id@ __ids_find end if 0 c.parent_count! end
                    begin
                        p e __g_field p! let key:str value:str in
                            key.len 0 == value.len 0 == and if break end
                            key match
                                ["author"] => value c.author.addr __g_person
                                ["committer"] => value c.committer.addr __g_person
                                ["encoding"] => value c.encoding!
                            end
                        end
                    again
                    p e over - c.message!
                    c 0
                end
            end
        end
    end
end

# The id of parent i, from 0.
[*, c:GitCommit | i:int] -> [* | id:GitId in c]
word git_parent let c:GitCommit i in c.tree@ i 1 + 24 * + as GitId end end

# The first line of the commit's message.
[* | c:GitCommit] -> [* | line:str in c]
word git_subject
    let c:GitCommit in
        c.message@ let m:str in
            while m.len 0 > and-if m.ptr u8@ '\n' == end do 1 m.ptr+! 1 m.len-! end
            m '\n' index_of_byte let n in m.ptr n 0 < if m.len else n end end __g_line
        end
    end
end

# Frees what git_tag left.
[* | own t:GitTag] -> [*]
word git_tag_free let t:GitTag in t.object_@ git_object_free t hfree end end

# The annotated tag of that id (GIT_WRONG_KIND for the id of something else).  Free it with
# git_tag_free.
[*, g:Git | id:GitId] -> [*, own t:GitTag | err:Err]
word git_tag
    git_object ?ret let o:GitObject in
        defer on-failure o git_object_free end
        o.kind@ GitKind.tag != if GIT_WRONG_KIND fail-ret end
        GitTag.size 24 + dup halloc dup rot memzero as GitTag let t:GitTag in
            defer on-failure t hfree end
            o t.object_! o.id@ t.id!
            t GitTag.size + as GitId t.target!
            o.data@ dup o.size@ + let p e in
                p e "object " t.target@ __g_line_id p!
                p 0 == if GIT_DAMAGED fail-ret end
                begin
                    p e __g_field p! let key:str value:str in
                        key.len 0 == value.len 0 == and if break end
                        key match
                            ["type"] =>
                                value match
                                    ["commit"] => GitKind.commit
                                    ["tree"] => GitKind.tree
                                    ["blob"] => GitKind.blob
                                    ["tag"] => GitKind.tag
                                    [_] => GIT_DAMAGED fail-ret
                                end t.target_kind!
                            ["tag"] => value t.name!
                            ["tagger"] => value t.tagger.addr __g_person
                        end
                    end
                again
                p e over - t.message!
            end
            t.target_kind@ as int 0 == if GIT_DAMAGED fail-ret end
            t 0
        end
    end
end

# ---------------------------------------------------------------------------
#  Trees
# ---------------------------------------------------------------------------

# What a folder has of one name.
struct GitEntry
    field name str
    field mode int              # 0o100644, 0o100755, 0o120000 (a symbolic link), 0o40000, 0o160000
    field kind GitKind          # a blob, a tree, or a commit: another repository's (a submodule)
    field id GitId
end

# A folder; its entries are good until git_tree_free.
struct GitTree
    field id GitId
    field count int
    field entries_ ptr
    field object_ GitObject*
end

# The mode as git takes it: of a file only whether it can be run counts.
[* | mode:int] -> [* | mode:int]
word __g_mode
    let m in
        m 0o170000 band match
            [0o100000] => m 0o100 band if 0o100755 else 0o100644 end
            [0o120000] => 0o120000
            [0o040000] => 0o40000
            [_] => 0o160000
        end
    end
end

[* | mode:int] -> [* | kind:GitKind]
word __g_mode_kind
    match
        [0o40000] => GitKind.tree
        [0o160000] => GitKind.commit
        [_] => GitKind.blob
    end
end

# The reading of a tree begins.
[*, it:__GitScan | o:GitObject] -> [*]
word __g_scan let it:__GitScan o:GitObject in o.data@ dup it.p! o.size@ + it.end_! end end

# Its next entry, in it.mode, it.name and it.id.
[* | it:__GitScan] -> [*, more:bool | err:Err]
word __g_scan_next
    let it:__GitScan in
        it.p@ it.end_@ 0 let p e mode in
            p e >= if 0 0 ret end
            begin
                p e >= if GIT_DAMAGED fail-ret end
                p u8@ '0' - 1 p+! let digit in
                    digit 7 u> if digit ' ' '0' - == if break end GIT_DAMAGED fail-ret end
                    mode 3 shl digit + mode!
                    mode 0o7777777 > if GIT_DAMAGED fail-ret end
                end
            again
            p e p - 0 index_of_byte let n in
                n 0 <= mode 0 == or p n + 21 + e > or if GIT_DAMAGED fail-ret end
                mode __g_mode it.mode! p n it.name!
                p n + 1 + dup it.id! 20 + it.p!
            end
        end
        1 0
    end
end

# The order of a tree's entries: by name, a folder's as if it ended in a `/`.
[*, a:str, a_mode:int, b:str | b_mode:int] -> [* | n:int]
word __g_order
    let a:str am b:str bm in
        a.len b.len min let n in
            a.ptr b.ptr n memcmp dup if ret end drop
            a.len n > if a.ptr n + u8@ elif am 0o40000 == if '/' else 0 end
            b.len n > if b.ptr n + u8@ elif bm 0o40000 == if '/' else 0 end
            -
        end
    end
end

# The tree's entry of that name: its mode (0: it has none) and its id, a part of the object.
[*, g:Git, o:GitObject | name:str] -> [*, mode:int, id:ptr | err:Err]
word __g_entry_in
    let g:Git o:GitObject name:str in
        g.scan_.addr as __GitScan let it:__GitScan in
            it o __g_scan
            while it __g_scan_next ?ret do
                it.name@ name streq if it.mode@ it.id@ 0 ret end
            end
        end
        0 0 as ptr 0
    end
end

# The first name of a path, and the path after it ("" "": there is none).
[* | path:str] -> [*, name:str | rest:str]
word __g_part
    let path:str in
        while path.len 0 > and-if path.ptr u8@ '/' == end do 1 path.ptr+! 1 path.len-! end
        path '/' index_of_byte let n in
            n 0 < if path "" else path.ptr n path.ptr n + path.len n - end
        end
    end
end

# What is at the path below the tree: its mode (0: nothing), its id put in near.
[*, g:Git, tree:ptr, path:str | near:ptr] -> [*, mode:int | err:Err]
word __g_at
    0o40000 let g:Git tree path:str near mode in
        near tree __g_copy
        begin
            path __g_part path! let name:str in
                name.len 0 == if break end
                mode 0o40000 != if 0 mode! break end
                g near as GitId git_object ?ret let o:GitObject in
                    defer o git_object_free end
                    o.kind@ GitKind.tree != if GIT_DAMAGED fail-ret end
                    g o name __g_entry_in ?ret let m id in
                        m mode!
                        m 0 == if break end
                        near id __g_copy
                    end
                end
            end
        again
        mode 0
    end
end

# Frees what git_tree left.
[* | own t:GitTree] -> [*]
word git_tree_free let t:GitTree in t.object_@ git_object_free t hfree end end

# The tree of that id, or of the commit or tag it is: `foreach` gives its entries, a GitEntry
# each.  Free it with git_tree_free.
[*, g:Git | id:GitId] -> [*, own t:GitTree | err:Err]
word git_tree
    let g:Git id in
        g id GitKind.tree __g_peel ?ret let o:GitObject in
            defer on-failure o git_object_free end
            # (an entry has 23 bytes at least)
            o.size@ 23 / 1 + GitEntry.size * GitTree.size + try_halloc as GitTree let t:GitTree in
                t 0 == if ENOMEM fail-ret end
                defer on-failure t hfree end
                o t.object_! o.id@ t.id! 0 t.count!
                t GitTree.size + t.entries_!
                g.scan_.addr as __GitScan t.entries_@ as GitEntry let it:__GitScan e:GitEntry in
                    it o __g_scan
                    while it __g_scan_next ?ret do
                        it.name@ e.name! it.mode@ e.mode! it.mode@ __g_mode_kind e.kind! it.id@ as GitId e.id!
                        e GitEntry.size + as GitEntry e!
                        1 t.count+!
                    end
                end
                t 0
            end
        end
    end
end

[* | t:GitTree] -> [* | n:int]
word git_tree_len GitTree.count@ end

# Entry i, from 0.
[*, t:GitTree | i:int] -> [* | e:GitEntry in t]
word git_entry_at swap GitTree.entries_@ swap GitEntry.size * + as GitEntry end

each-with GitTree git_tree_len git_entry_at

# What is at the path in the commit, tag or tree: its name is the path's last part ("" for the
# top folder itself, the path "").  GIT_NOT_FOUND when there is nothing.  Free it with
# git_entry_free.
[*, g:Git, id:GitId | path:str] -> [*, own e:GitEntry | err:Err]
word git_entry
    let g:Git id path:str in
        while path.len 0 > and-if path.ptr path.len + 1 - u8@ '/' == end do 1 path.len-! end
        g id GitKind.tree __g_peel ?ret let top:GitObject in
            defer top git_object_free end
            GitEntry.size 24 + path.len + 1 + halloc as GitEntry let e:GitEntry in
                defer on-failure e hfree end
                e GitEntry.size + as GitId e.id!
                g top.id@ path e.id@ __g_at ?ret let mode in
                    mode 0 == if GIT_NOT_FOUND fail-ret end
                    mode e.mode! mode __g_mode_kind e.kind!
                end
                path path_base let name:str in
                    e GitEntry.size + 24 + name memcpy + 0 u8!
                    e GitEntry.size + 24 + name.len e.name!
                end
                e 0
            end
        end
    end
end

# Frees what git_entry left.
[* | own e:GitEntry] -> [*]
word git_entry_free hfree end

# The file at the path in the commit, tag or tree: its bytes, git_data (of a symbolic link, the
# path it goes to).  GIT_WRONG_KIND for a folder.  Free it with git_object_free.
[*, g:Git, id:GitId | path:str] -> [*, own o:GitObject | err:Err]
word git_file
    let g:Git id path:str in
        g id path git_entry ?ret let e:GitEntry in
            defer e git_entry_free end
            e.kind@ GitKind.blob != if GIT_WRONG_KIND fail-ret end
            g e.id@ git_object ?ret let o:GitObject in
                o.kind@ GitKind.blob != if o git_object_free GIT_DAMAGED fail-ret end
                o 0
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The history
# ---------------------------------------------------------------------------

# A commit in a walk.
struct __GitNode
    field id u8 24
    field tree u8 24
    field date int
    field order int             # the how manieth it was that came into the queue
    field place int             # where it is in the commit-graph file, from 1 (0: not looked for)
    field loaded int
    field seen int
    field parent_count int
    field parents ptr
    field set ptr               # git_last_commits: a byte for each entry that is looked for from here
    field times int
end

# What a walk found behind the rest of its path in a tree.
struct __GitFound
    field id u8 24              # the tree's
    field mode int              # 0: nothing
    field entry u8 24
end

# A walk from commits to their parents, the newest first.
struct GitWalk
    field git_ Git*
    field room_ ptr
    field nodes_ __GitIds*
    field heap_ ptr             # the queue: the commit that is next on top
    field heap_len_ int
    field heap_cap_ int
    field count_ int
    field path_ str             # only commits that changed this ("": all)
    field parts_ List(str)
    field found_ ptr            # by the place in the path, what was found in each tree
    field way_ ptr              # room for the trees on the way to the path
    field err_ int
end

# A walk through the history in the order of `git log`: git_walk_from says where it starts, each
# git_walk_next gives a commit.  With a path that is not "" only the commits that changed the
# file or folder there, as `git log -- PATH` has them: of a merge, when one of its parents has
# the same there, only that one is followed; renames are not.  Free it with git_walk_free,
# before git_close.
[*, g:Git | path:str] -> [* | own w:GitWalk]
word git_walk
    GitWalk.size halloc dup GitWalk.size memzero as GitWalk let g:Git path:str w:GitWalk in
        g w.git_!
        16384 arena_new_heap w.room_!
        w.room_@ 256 __ids_new w.nodes_!
        64 w.heap_cap_! 64 cells halloc w.heap_!
        w.room_@ path arena_strdup w.path_!
        strlist_new w.parts_!
        w.path_@ let rest:str in
            begin
                rest __g_part rest! let name:str in
                    name.len 0 == if break end
                    w.parts_@ name strlist_push w.parts_!
                end
            again
        end
        w.parts_@ strlist_len 1 + cells let size in
            w.room_@ size arena_zalloc w.found_! w.room_@ size arena_zalloc w.way_!
        end
        w
    end
end

[* | own w:GitWalk] -> [*]
word git_walk_free
    let w:GitWalk in
        w.parts_@ strlist_len for i in w.found_@ i cell@ __ids_free end
        w.heap_len_@ for i in w.heap_@ i cell@ as __GitNode __GitNode.set@ dup if hfree else drop end end
        w.parts_@ strlist_free w.nodes_@ __ids_free w.room_@ arena_free w.heap_@ hfree w hfree
    end
end

# Whether a comes before b: the later date, then what came into the queue first.
[*, a:__GitNode | b:__GitNode] -> [* | bool]
inline word __w_before?
    let a:__GitNode b:__GitNode in
        a.date@ b.date@ == if a.order@ b.order@ < else a.date@ b.date@ > end
    end
end

[*, w:GitWalk | n:__GitNode] -> [*]
word __w_push
    let w:GitWalk n:__GitNode in
        w.count_@ n.order! 1 w.count_+!
        w.heap_len_@ w.heap_cap_@ == if
            w.heap_cap_@ 2 * w.heap_cap_!
            w.heap_@ w.heap_cap_@ cells hrealloc w.heap_!
        end
        w.heap_@ w.heap_len_@ let heap i in
            1 w.heap_len_+!
            while i 0 > do
                i 1 - 1 shr let up in
                    heap up cell@ as __GitNode let above:__GitNode in
                        n above __w_before? not if break end
                        heap i above cell!
                    end
                    up i!
                end
            end
            heap i n cell!
        end
    end
end

# The commit that is next (the queue is not empty).
[* | w:GitWalk] -> [* | n:__GitNode]
word __w_pop
    let w:GitWalk in
        1 w.heap_len_-!
        w.heap_@ w.heap_len_@ 0 let heap len i in
            heap 0 cell@ as __GitNode heap len cell@ as __GitNode let top:__GitNode n:__GitNode in
                begin
                    i 2 * 1 + let down in
                        down len >= if break end
                        down 1 + len < and-if heap down 1 + cell@ as __GitNode heap down cell@ as __GitNode __w_before? end
                        if 1 down+! end
                        heap down cell@ as __GitNode let below:__GitNode in
                            below n __w_before? not if break end
                            heap i below cell!
                        end
                        down i!
                    end
                again
                heap i n cell!
                top
            end
        end
    end
end

[*, w:GitWalk | id:ptr] -> [* | n:__GitNode]
inline word __w_node let w:GitWalk id in w.nodes_@ id __GitNode.size __ids_entry drop as __GitNode end end

# Where the commit is in the commit-graph file, from 1, 0 when it is not there.
[*, g:Git | id:ptr] -> [* | place:int]
word __g_graph_find
    let g:Git id in
        id u8@ g.graph_ids_@ g.graph_fan_@ let b ids fan in
            b if fan b 1 - 4 * + be32@ else 0 end fan b 4 * + be32@ let lo hi in
                while lo hi < do
                    lo hi + 1 shr let m in
                        ids m 20 * + id 20 memcmp let order in
                            order 0 == if m 1 + ret end
                            order 0 < if m 1 + lo! else m hi! end
                        end
                    end
                end
            end
        end
        0
    end
end

# Parent i of the commit is the one at that place of the commit-graph file, from 0.
[*, w:GitWalk, n:__GitNode, i:int | place:int] -> [* | ok:bool]
word __w_graph_parent
    let w:GitWalk n:__GitNode i place in
        w.git_@ let g:Git in
            place g.graph_count_@ >= if 0 ret end
            w g.graph_ids_@ place 20 * + __w_node let p:__GitNode in
                place 1 + p.place!
                n.parents@ i p cell!
            end
        end
        1
    end
end

# What a walk needs of the commit, from the commit-graph file.
[*, w:GitWalk | n:__GitNode] -> [* | err:Err]
word __w_from_graph
    over GitWalk.git_@ let w:GitWalk n:__GitNode g:Git in
        g.graph_data_@ n.place@ 1 - 36 * + let e in
            n.tree.addr e __g_copy
            e 28 + be32@ 3 band 32 shl e 32 + be32@ bor n.date!
            e 20 + be32@ e 24 + be32@ let first second in
                0 let more in
                    first 0x70000000 == if 0
                    elif second 0x70000000 == if 1
                    elif second 0x80000000 < if 2
                    else
                        second 0x7fffffff band second!
                        begin
                            second more + g.graph_more_count_@ >= if GIT_DAMAGED fail-ret end
                            g.graph_more_@ second more + 4 * + u8@ 128 band 1 more+! if break end
                        again
                        more 1 +
                    end n.parent_count!
                    w.room_@ n.parent_count@ cells arena_alloc n.parents!
                    n.parent_count@ 0 > and-if w n 0 first __w_graph_parent not end if GIT_DAMAGED fail-ret end
                    more 0 == if
                        n.parent_count@ 2 == and-if w n 1 second __w_graph_parent not end if GIT_DAMAGED fail-ret end
                    end
                    more for i in
                        w n i 1 + g.graph_more_@ second i + 4 * + be32@ 0x7fffffff band __w_graph_parent not if GIT_DAMAGED fail-ret end
                    end
                end
            end
        end
        1 n.loaded! 0
    end
end

# What a walk needs of the commit: its tree, its date and its parents.
[*, w:GitWalk | n:__GitNode] -> [* | err:Err]
word __w_load
    over GitWalk.git_@ let w:GitWalk n:__GitNode g:Git in
        n.loaded@ if 0 ret end
        g.graph_count_@ if
            n.place@ 0 == if g n.id.addr __g_graph_find n.place! end
            n.place@ if w n __w_from_graph ret end
        end
        g n.id.addr as GitId git_object ?ret let o:GitObject in
            defer o git_object_free end
            o.kind@ GitKind.commit != if GIT_DAMAGED fail-ret end
            o.data@ dup o.size@ + let p e in
                p e "tree " n.tree.addr __g_line_id p!
                p 0 == if GIT_DAMAGED fail-ret end
                # (48 bytes each)
                0 let count in
                    while p count 48 * + 48 + e <= and-if p count 48 * + "parent " drop 7 memeq end do 1 count+! end
                    w.room_@ count cells arena_alloc n.parents!
                    count n.parent_count!
                    24 halloc let id in
                        defer id hfree end
                        count for i in
                            p e "parent " id __g_line_id p!
                            p 0 == if GIT_DAMAGED fail-ret end
                            n.parents@ i w id __w_node cell!
                        end
                    end
                end
                begin
                    p e __g_field p! let key:str value:str in
                        key.len 0 == value.len 0 == and if break end
                        key "committer" streq if
                            value value '>' last_index_of_byte 1 + let at in at - swap at + swap end
                            ltrim __g_digits 2drop n.date!
                            break
                        end
                    end
                again
            end
        end
        g.shallow_@ and-if g.shallow_@ n.id.addr __ids_find end if 0 n.parent_count! end
        1 n.loaded! 0
    end
end

# What the walk's path is in the tree: each tree on the way is read once in a walk.
[*, w:GitWalk | tree:ptr] -> [*, f:__GitFound | err:Err]
word __w_path
    over GitWalk.git_@ 0 as __GitFound 0 let w:GitWalk tree g:Git f:__GitFound i in
        w.parts_@ strlist_len let count in
            begin
                w.found_@ i cell@ 0 == if w.found_@ i w.room_@ 64 __ids_new cell! end
                w.found_@ i cell@ as __GitIds tree __GitFound.size __ids_entry let found new in
                    found as __GitFound f!
                    new not if break end
                end
                # (until the rest of the way is known it has nothing there)
                w.way_@ i f cell!
                1 i+!
                g tree as GitId git_object ?ret let o:GitObject in
                    defer o git_object_free end
                    o.kind@ GitKind.tree != if GIT_DAMAGED fail-ret end
                    g o w.parts_@ i 1 - strlist_get __g_entry_in ?ret let mode id in
                        mode 0 == if break end
                        f.entry.addr id __g_copy
                        i count == if mode f.mode! break end
                        mode 0o40000 != if break end
                    end
                end
                f.entry.addr tree!
            again
            # (it is the same for all trees above)
            i for k in
                w.way_@ k cell@ as __GitFound let above:__GitFound in
                    above f != if f.mode@ above.mode! above.entry.addr f.entry.addr __g_copy end
                end
            end
        end
        f 0
    end
end

# The walk's path in the two commits: whether it is the same there.
[*, w:GitWalk, a:__GitNode | b:__GitNode] -> [*, same:bool | err:Err]
word __w_same
    let w:GitWalk a:__GitNode b:__GitNode in
        a.tree.addr as GitId b.tree.addr as GitId git_same? if 1 0 ret end
        w.parts_@ strlist_len 0 == if 0 0 ret end
        w a.tree.addr __w_path ?ret w b.tree.addr __w_path ?ret let x:__GitFound y:__GitFound in
            x.mode@ y.mode@ == and-if x.mode@ 0 == or-if x.entry.addr as GitId y.entry.addr as GitId git_same? end end
        end
        0
    end
end

# The commit into the queue, when it was not there before.
[*, w:GitWalk | n:__GitNode] -> [* | err:Err]
word __w_add
    let w:GitWalk n:__GitNode in
        n.seen@ if 0 ret end
        w n __w_load ?ret
        1 n.seen!
        w n __w_push
        0
    end
end

# The walk starts at the commit (or what a tag is for) too.
[*, w:GitWalk | id:GitId] -> [* | err:Err]
word git_walk_from
    let w:GitWalk id in
        w.git_@ id GitKind.commit __g_peel ?ret let o:GitObject in
            w o.id@ __w_node o git_object_free let n in w n __w_add end
        end
    end
end

[* | w:GitWalk] -> [*, n:__GitNode|0 | err:Err]
word __w_next
    let w:GitWalk in
        begin
            w.heap_len_@ 0 == if 0 as __GitNode 0 ret end
            w.git_@ __g_step ?ret
            w __w_pop let n:__GitNode in
                1 -1 let changed only in
                    w.parts_@ strlist_len if
                        n.parent_count@ 0 == if
                            w n.tree.addr __w_path ?ret __GitFound.mode@ 0 != changed!
                        end
                        n.parent_count@ for i in
                            n.parents@ i cell@ as __GitNode let p:__GitNode in
                                w p __w_load ?ret
                                w n p __w_same ?ret if 0 changed! i only! break end
                            end
                        end
                    end
                    n.parent_count@ for i in
                        only 0 < only i == or if w n.parents@ i cell@ as __GitNode __w_add ?ret end
                    end
                    changed if n 0 ret end
                end
            end
        again
        0 as __GitNode 0
    end
end

# The next commit, 0 when there are no more.  After an error each call gives it again.
[* | w:GitWalk] -> [*, id:GitId|0 in w | err:Err]
word git_walk_next
    let w:GitWalk in
        w.err_@ if w.err_@ as Err fail-ret end
        w __w_next let n err in
            err if err as int w.err_! err fail-ret end
            # (the id is at the start of it)
            n as GitId 0
        end
    end
end

# The commits from that one (a commit's id, or a tag's) back, in the order of `git log`, at
# most `most` of them; with a path that is not "" only those that changed it (see git_walk,
# which also starts at several).  Free the list with da_free.
[*, g:Git, id:GitId, path:str | most:int] -> [*, own ids:List(GitId) | err:Err]
word git_log
    let g:Git id path:str most in
        g path git_walk let w:GitWalk in
            defer w git_walk_free end
            w id git_walk_from ?ret
            16 da_new as List(GitId) let ids:List(GitId) in
                defer on-failure ids da_free end
                while ids da_len most < do
                    w git_walk_next ?ret let next in
                        next 0 == if break end
                        ids g next __g_keep_id da_push ids!
                    end
                end
                ids 0
            end
        end
    end
end

# A commit looked at for git_last_commits: what the folder has in a parent as it is here is
# looked for there, for the rest this is the last one that changed it.
[*, w:GitWalk, n:__GitNode, t:GitTree | out:List(GitId)] -> [*, done:int | err:Err]
word __w_last
    3 pick GitWalk.git_@ 0 let w:GitWalk n:__GitNode t:GitTree out g:Git done in
        n.set@ t.count@ let set count in
            0 n.set!
            defer set if set hfree end end
            n.parent_count@ for i in
                n.parents@ i cell@ as __GitNode let p:__GitNode in
                    w p __w_load ?ret
                    w n p __w_same ?ret if
                        # (all of it)
                        p.set@ 0 == if set p.set! 0 as ptr set! w p __w_push
                        else count for k in set k + u8@ if p.set@ k + 1 u8! end end end
                        done 0 ret
                    end
                    p.tree.addr 0o40000 let folder mode in
                        w.parts_@ strlist_len if
                            w folder __w_path ?ret let f:__GitFound in f.entry.addr folder! f.mode@ mode! end
                        end
                        mode 0o40000 != if continue end
                        g folder as GitId git_object ?ret let o:GitObject in
                            defer o git_object_free end
                            o.kind@ GitKind.tree != if GIT_DAMAGED fail-ret end
                            g.scan_.addr as __GitScan t.entries_@ as GitEntry 0 let it:__GitScan e:GitEntry k in
                                it o __g_scan
                                while k count < and-if it __g_scan_next ?ret end do
                                    # (both are in order)
                                    begin
                                        e.name@ it.name@ streq and-if e.mode@ 0o40000 == it.mode@ 0o40000 == == end if
                                            set k + u8@ and-if e.mode@ it.mode@ == and-if e.id@ it.id@ as GitId git_same? end end if
                                                p.set@ 0 == if count halloc dup p.set! count memzero w p __w_push end
                                                p.set@ k + 1 u8! set k + 0 u8!
                                            end
                                            e GitEntry.size + as GitEntry e! 1 k+! break
                                        end
                                        e.name@ e.mode@ it.name@ it.mode@ __g_order 0 > if break end
                                        e GitEntry.size + as GitEntry e! 1 k+!
                                        k count >= if break end
                                    again
                                end
                            end
                        end
                    end
                end
            end
            count for k in
                set k + u8@ if out k g n.id.addr __g_keep_id da_set_at 1 done+! end
            end
        end
        done 0
    end
end

# For each entry of the folder at the path (as git_tree has them, in its order) the last commit
# that changed it, from that commit back: what `git log -1 -- ENTRY` says of each, found in one
# walk.  Free the list with da_free.
[*, g:Git, id:GitId | path:str] -> [*, own ids:List(GitId) | err:Err]
word git_last_commits
    let g:Git id path:str in
        g path git_walk let w:GitWalk in
            defer w git_walk_free end
            w id git_walk_from ?ret
            w __w_pop let n:__GitNode in
                g n.tree.addr as GitId path git_entry ?ret let e:GitEntry in
                    defer e git_entry_free end
                    e.kind@ GitKind.tree != if GIT_WRONG_KIND fail-ret end
                    g e.id@ git_tree ?ret
                end
                let t:GitTree in
                    defer t git_tree_free end
                    t.count@ let left in
                        left 1 max da_new as List(GitId) let out:List(GitId) in
                            defer on-failure out da_free end
                            left for out 0 as GitId da_push out! end
                            left 0 == if out 0 ret end
                            left halloc dup n.set! left 1 memset
                            w n __w_push
                            while left 0 > w.heap_len_@ 0 > and do
                                g __g_step ?ret
                                w __w_pop let c:__GitNode in
                                    # (a parent that is newer than its child comes more than once; no
                                    # history has that often)
                                    1 c.times+!
                                    c.times@ 1000 > if c.set@ hfree 0 as ptr c.set! GIT_DAMAGED fail-ret end
                                    w c t out __w_last ?ret left-!
                                end
                            end
                            out 0
                        end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The difference between two trees
# ---------------------------------------------------------------------------

enum GitWhat added changed deleted end

# A path that two trees have different.
struct GitChange
    field what GitWhat
    field path str
    field old_mode int          # 0 and 0 when it was added
    field old_id GitId
    field new_mode int          # 0 and 0 when it was deleted
    field new_id GitId
end

struct GitChanges
    field more int              # there are more than were asked for
    field list_ List(any)
    field room_ ptr
    field most_ int
    field path_ ptr             # a strbuf: the folder that is looked at
    field trees_ int
    field git_ Git*
end

[* | c:GitChanges] -> [* | n:int]
word git_changes_len GitChanges.list_@ da_len end

[*, c:GitChanges | i:int] -> [* | x:GitChange in c]
word git_change_at swap GitChanges.list_@ swap da_get as GitChange end

each-with GitChanges git_changes_len git_change_at

[* | own c:GitChanges] -> [*]
word git_changes_free
    let c:GitChanges in c.list_@ da_free c.room_@ arena_free c.path_@ strbuf_free c hfree end
end

const __G_TREES 10000000        # so many trees are read for one difference

# One more path in the list (an id of 0: it has none).
[*, c:GitChanges, name:str, old_mode:int, old_id:ptr|0, new_mode:int | new_id:ptr|0] -> [*]
word __d_note
    let c:GitChanges name:str old_mode old_id new_mode new_id in
        c.list_@ da_len c.most_@ >= if 1 c.more! ret end
        c.room_@ GitChange.size 48 + arena_zalloc as GitChange let x:GitChange in
            old_mode x.old_mode! new_mode x.new_mode!
            old_id if x GitChange.size + as GitId x.old_id! x.old_id@ old_id __g_copy end
            new_id if x GitChange.size + 24 + as GitId x.new_id! x.new_id@ new_id __g_copy end
            old_id 0 == if GitWhat.added elif new_id 0 == if GitWhat.deleted else GitWhat.changed end x.what!
            c.path_@ strbuf_len let n in
                c.path_@ name strbuf_append let path in c.room_@ path strbuf_str arena_strdup x.path! end
                c.path_@ n strbuf_truncate drop
            end
            c.list_@ x da_push c.list_!
        end
    end
end

# The reading of a tree begins; one of id 0 has no entries.  The object is the caller's.
[*, c:GitChanges, it:__GitScan | id:ptr|0] -> [*, own o:GitObject|0 | err:Err]
word __d_open
    let c:GitChanges it:__GitScan id in
        0 as ptr it.p! 0 as ptr it.end_!
        id 0 == if 0 as GitObject 0 ret end
        1 c.trees_+!
        c.trees_@ __G_TREES > if GIT_TOO_LARGE fail-ret end
        c.git_@ __g_step ?ret
        c.git_@ id as GitId git_object ?ret let o:GitObject in
            o.kind@ GitKind.tree != if o git_object_free GIT_DAMAGED fail-ret end
            it o __g_scan
            o 0
        end
    end
end

# Two trees that are read side by side, in a folder of two others.
struct __GitLevel
    field up __GitLevel*
    field a __GitScan
    field b __GitScan
    field a_object GitObject*
    field b_object GitObject*
    field a_more int
    field b_more int
    field path_len int          # of the folder they are in
end

[*, c:GitChanges | l:__GitLevel] -> [* | up:__GitLevel]
word __d_leave
    let c:GitChanges l:__GitLevel in
        l.a_object@ dup if git_object_free else drop end
        l.b_object@ dup if git_object_free else drop end
        c.path_@ l.path_len@ strbuf_truncate drop
        l.up@ l hfree
    end
end

# The two trees, either of them 0 for none, are read next.
[*, c:GitChanges, l:__GitLevel|0, old:ptr|0, new:ptr|0 | path_len:int] -> [*, new:__GitLevel | err:Err]
word __d_enter
    let c:GitChanges up:__GitLevel old new path_len in
        __GitLevel.size halloc dup __GitLevel.size memzero as __GitLevel let l:__GitLevel in
            defer on-failure c l __d_leave drop end
            up l.up! path_len l.path_len!
            c l.a.addr as __GitScan old __d_open ?ret l.a_object!
            c l.b.addr as __GitScan new __d_open ?ret l.b_object!
            l.a.addr as __GitScan __g_scan_next ?ret l.a_more!
            l.b.addr as __GitScan __g_scan_next ?ret l.b_more!
            l 0
        end
    end
end

# An error in l: the level after it that was just begun ends.
[*, err:Err, c:GitChanges, next:__GitLevel | l:__GitLevel] -> [* | err:Err]
word __d_back let c:GitChanges next:__GitLevel l:__GitLevel in next l != if c next __d_leave drop end end end

# The next entries of the two trees are compared: a folder both or one of them has is the level
# after this.
[*, c:GitChanges | l:__GitLevel] -> [*, next:__GitLevel | err:Err]
word __d_step
    let c:GitChanges l:__GitLevel in
        l.a.addr as __GitScan l.b.addr as __GitScan let a:__GitScan b:__GitScan in
            l.a_more@ not if 1 elif l.b_more@ not if -1 else a.name@ a.mode@ b.name@ b.mode@ __g_order end
            a.mode@ a.id@ b.mode@ b.id@ l let order am ai bm bi next:__GitLevel in
                order 0 < if 0 bm! 0 as ptr bi! end
                order 0 > if 0 am! 0 as ptr ai! end
                order 0 == and-if am bm == ai as GitId bi as GitId git_same? and end not if
                    order 0 > if b.name@ else a.name@ end let name:str in
                        am 0o40000 == bm 0o40000 == or if
                            c.path_@ strbuf_len let n in
                                c.path_@ name strbuf_append "/" strbuf_append drop
                                c l ai bi n __d_enter ?ret next!
                            end
                        else c name am ai bm bi __d_note end
                    end
                end
                # (this level goes on behind them)
                order 0 <= if a __g_scan_next dup if c next l __d_back fail-ret end drop l.a_more! end
                order 0 >= if b __g_scan_next dup if c next l __d_back fail-ret end drop l.b_more! end
                next 0
            end
        end
    end
end

# The paths that are different in the two trees.
[*, c:GitChanges, old:ptr|0 | new:ptr|0] -> [* | err:Err]
word __d_trees
    let c:GitChanges old new in
        c 0 as __GitLevel old new 0 __d_enter ?ret 1 let l:__GitLevel levels in
            defer while l do c l __d_leave l! end end
            while l do
                l.a_more@ l.b_more@ or c.more@ not and if
                    c l __d_step ?ret let next in
                        next l != if 1 levels+! end
                        next l!
                    end
                    # (a tree that is in itself)
                    levels 4096 > if GIT_DAMAGED fail-ret end
                else c l __d_leave l! 1 levels-! end
            end
        end
        0
    end
end

# The paths of the files that are different in the two commits, tags or trees, in git's order, at
# most `most` of them (c.more@ says whether there are more).  0 stands for a tree with nothing
# in it: `0 id` has all files of a commit as added.  A file that was renamed is one deleted
# and one added.  `foreach` gives a GitChange each.  Free them with git_changes_free.
[*, g:Git, old:GitId|0, new:GitId|0 | most:int] -> [*, own c:GitChanges | err:Err]
word git_diff
    GitChanges.size halloc dup GitChanges.size memzero as GitChanges let g:Git old new most c:GitChanges in
        defer on-failure c git_changes_free end
        g c.git_! most c.most_!
        16 da_new as List(any) c.list_! 4096 arena_new_heap c.room_! 256 strbuf_new c.path_!
        48 halloc let ids in
            defer ids hfree end
            old if g old GitKind.tree __g_peel ?ret let o:GitObject in ids o.id@ __g_copy o git_object_free ids old! end end
            new if g new GitKind.tree __g_peel ?ret let o:GitObject in ids 24 + o.id@ __g_copy o git_object_free ids 24 + new! end end
            old 0 != new 0 != and and-if old new git_same? end if c 0 ret end
            c old new __d_trees ?ret
        end
        c 0
    end
end
