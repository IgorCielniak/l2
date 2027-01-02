# packages - dependencies on git repositories: l2 add, deps, update and remove
#
# project.sl names them with lines `# dep NAME URL [REF]`; each is cloned
# into the project's deps/NAME (one flat directory, a dependency's own
# dependencies there too), which `flags "-I deps"` puts on the import path:
# `import NAME/file.sl`.  l2.lock, beside project.sl, holds the commit of
# each (NAME URL COMMIT lines): `l2 deps` checks them out, `l2 update`
# moves them to their REF's newest commit (a branch or a tag; the default
# branch without one).  Building a project fetches what deps/ lacks.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import process.sl
import errno.sl
import lang/is.sl
import ../shared/whole.sl
import plugins/registry.sl

# The file's text (a new string); 0 when there is no such file.  One that cannot be
# read ends the driver: taken for one without dependencies, it would cost the lock's
# commits.
[*, path:ptr | path_len:int] -> [*, text:ptr, len:int | there:bool]
word text-of
    let path:str in
        path file_read dup if
            is? [-2 | -20] not if "l2: cannot read " path str_cat fail end
            0
        else drop 1 end
    end
end

# The `# dep NAME URL [REF]` lines of a project file: three strings each
# (NAME, URL, REF; REF "" for none), copies; none when there is no such file.
[*, path:ptr | path_len:int] -> [* | sl:List(str)]
word dep-lines
    strlist_new
    let pa pn deps in
        pa pn text-of not if 2drop deps ret end
        let ta tn in
            ta tn lines
            let ls in
                ls strlist_len for j in
                    j ls swap strlist_get trim
                    2dup "# dep " starts_with? if
                        6 - swap 6 + swap split_ws
                        let f in
                            f strlist_len 2 < f strlist_len 3 > or if
                                "l2: " pa pn str_cat ": a dependency's line is `# dep NAME URL [REF]`" str_cat fail
                            end
                            deps f 0 strlist_get str_copy strlist_push
                            f 1 strlist_get str_copy strlist_push
                            f strlist_len 3 == if f 2 strlist_get str_copy else "" str_copy end strlist_push
                            deps!
                            f strlist_free
                        end
                    else
                        2drop
                    end
                end
                ls strlist_free
            end
            ta tn str_free
        end
        deps
    end
end

# l2.lock's entries: three strings each (NAME, URL, COMMIT); none when
# there is no lock file.
[*, path:ptr | path_len:int] -> [* | sl:List(str)]
word lock-lines
    strlist_new
    let pa pn locks in
        pa pn text-of not if 2drop locks ret end
        let ta tn in
            ta tn lines
            let ls in
                ls strlist_len for j in
                    j ls swap strlist_get trim
                    2dup "#" starts_with? over 0 == or if
                        2drop
                    else
                        split_ws
                        let f in
                            f strlist_len 3 == if
                                locks f 0 strlist_get str_copy strlist_push
                                f 1 strlist_get str_copy strlist_push f 2 strlist_get str_copy strlist_push
                                locks!
                            end
                            f strlist_free
                        end
                    end
                end
                ls strlist_free
            end
            ta tn str_free
        end
        locks
    end
end

# The entry (of three strings) whose first is the name: its first
# string's index, or -1.
[*, sl:List(str), name:ptr | name_len:int] -> [* | i:int]
word triple-find
    let sl na nn in
        sl strlist_len 3 / for j in
            j 3 *
            let i in
                sl i strlist_get na nn streq if i ret end
            end
        end
        -1
    end
end

# git with the arguments (the list, freed): its stdout trimmed (a new
# string) and its exit code; its stderr shown when it fails.
[* | sl:List(str)] -> [*, out:ptr, out_len:int | code:int]
word git
    let sl in
        "git" cmd_new
        sl strlist_len for j in j sl swap strlist_get cmd_arg end
        dup cmd_capture
        let cmd oa on ea en code in
            cmd cmd_free
            code 0 != if ea en ewrite_buf end
            ea en str_free sl strlist_free
            oa on trim str_copy oa on str_free code
        end
    end
end

# The same where only whether it failed is asked.
[* | sl:List(str)] -> [* | failed:int]
word git-fails? git let said:str code in said str_free code end end

# git's arguments for a command in DIR (-C DIR), to add to.
[*, dir:ptr | dir_len:int] -> [* | sl:List(str)]
word git-in let da dn in strlist_new "-C" strlist_push da dn strlist_push end end

# The commit REV names in the clone DIR (a new string).
[*, dir:ptr, dir_len:int, rev:ptr | rev_len:int] -> [*, addr:ptr, len:int | ok:bool]
word rev-commit
    let da dn ra rn in
        da dn git-in "rev-parse" strlist_push "--verify" strlist_push "--quiet" strlist_push
        ra rn "^{commit}" str_cat strlist_push
        # (rev-parse says nothing on stderr with --quiet)
        git
        0 == over 0 > and
    end
end

# The commit a dependency's REF names: origin's branch of that name, else
# the tag or commit; the default branch (origin/HEAD) for "".
[*, dir:ptr, dir_len:int, ref:ptr | ref_len:int] -> [*, addr:ptr, len:int | ok:bool]
word ref-commit
    let da dn ra rn in
        rn 0 == if da dn "origin/HEAD" rev-commit ret end
        da dn "origin/" ra rn str_cat rev-commit if 1 ret end
        2drop
        da dn ra rn rev-commit
    end
end

# A commit's first 12 digits.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word short 12 min end

# A dependency cloned when it is missing and checked out at its commit:
# the locked one (when its URL is the lock's), or REF's newest (update
# fetches first).  The commit (a new string).
[*, dir:ptr, dir_len:int, name:ptr, name_len:int, url:ptr, url_len:int, ref:ptr, ref_len:int, locked:ptr, locked_len:int | update:bool] -> [*, addr:ptr | len:int]
word sync-dep
    let da dn na nn ua un ra rn la ln upd in
        da dn "deps" path_join na nn path_join 0
        let pa pn fresh in
            pa pn exists? not if
                1 fresh!
                da dn "deps" path_join mkdir_p ignore
                "l2: fetching " na nn str_cat " from " str_cat ua un str_cat eputs
                strlist_new "clone" strlist_push "--quiet" strlist_push ua un strlist_push pa pn strlist_push
                git nip nip 0 != if "l2: cannot clone " ua un str_cat fail end
            end
            upd if
                pa pn git-in "fetch" strlist_push "--quiet" strlist_push "--tags" strlist_push "origin" strlist_push
                git nip nip 0 != if "l2: cannot fetch " na nn str_cat fail end
            end
            ln upd not and if la ln str_copy 1 else pa pn ra rn ref-commit end
            not if
                # (a clone made for a REF it lacks goes again)
                2drop fresh if pa pn rm_tree ignore end
                "l2: " na nn str_cat ": no " str_cat
                rn if "'" ra rn str_cat "'" str_cat else "default branch" str_copy end str_cat
                " in " str_cat ua un str_cat fail
            end
            let ca cn in
                pa pn "HEAD" rev-commit drop
                let ha hn in
                    ha hn ca cn streq not if
                        pa pn git-in "checkout" strlist_push "--quiet" strlist_push "--detach" strlist_push
                        ca cn strlist_push git nip nip
                        dup 0 != if
                            # (a commit the clone does not have yet)
                            drop
                            pa pn git-in "fetch" strlist_push "--quiet" strlist_push "--tags" strlist_push "origin" strlist_push git 2drop drop
                            pa pn git-in "checkout" strlist_push "--quiet" strlist_push "--detach" strlist_push
                            ca cn strlist_push git nip nip
                        end
                        0 != if "l2: " na nn str_cat ": cannot check out " str_cat ca cn str_cat fail end
                        "l2: " na nn str_cat " at " str_cat ca cn short str_cat eputs
                    end
                    ha hn str_free
                end
                ca cn
            end
        end
    end
end

# l2.lock written: the entries (three strings each).
[*, dir:ptr, dir_len:int | entries:ptr] -> [*]
word write-lock
    let da dn sl in
        256 strbuf_new "# l2.lock: the commit of each dependency (l2 deps checks them out, l2 update moves them)\n" strbuf_append
        sl strlist_len 3 / for j in
            j 3 *
            let i in
                sl i strlist_get strbuf_append 32 strbuf_append_char
                sl i 1 + strlist_get strbuf_append 32 strbuf_append_char
                sl i 2 + strlist_get strbuf_append 10 strbuf_append_char
            end
        end
        let sb in
            da dn "l2.lock" path_join sb strbuf_str write_whole if "l2: cannot write l2.lock" fail end
            sb strbuf_free
        end
    end
end

# Every dependency of the project (and theirs) present at its commit,
# l2.lock written: how many there are.  update moves the ones NAMES has
# (all of them when it is empty) to their REF's newest commit.
[*, project:ptr, project_len:int, update:int | names:ptr] -> [* | n:int]
word sync-deps
    let pa pn upd names in
        pa pn path_dir
        let da dn in
            pa pn dep-lines da dn "l2.lock" path_join lock-lines strlist_new 0
            let deps locks out_ i in
                while i deps strlist_len < do
                    deps i strlist_get deps i 1 + strlist_get deps i 2 + strlist_get
                    let na nn ua un ra rn in
                        out_ na nn triple-find
                        dup 0 >= if
                            out_ swap 1 + strlist_get ua un streq not if
                                "l2: two URLs for the dependency " na nn str_cat fail
                            end
                        else
                            drop
                            locks na nn triple-find
                            dup 0 >= if
                                dup locks swap 1 + strlist_get ua un streq if
                                    locks swap 2 + strlist_get
                                else
                                    drop 0 0
                                end
                            else
                                drop 0 0
                            end
                            upd names strlist_len 0 == names na nn strlist_contains? or and
                            let la ln u in
                                da dn na nn ua un ra rn la ln u sync-dep
                                let ca cn in
                                    out_ na nn strlist_push ua un strlist_push ca cn strlist_push out_!
                                end
                            end
                            # (its own dependencies, after the project's)
                            "deps/" na nn str_cat let sub:str in da dn sub path_join sub str_free end let into:str in
                                into "project.sl" path_join let file:str in
                                    file dep-lines let sub in deps sub strlist_extend deps! sub strlist_free end
                                    file str_free
                                end
                                into str_free
                            end
                        end
                    end
                    3 i+!
                end
                out_ strlist_len 0 > locks strlist_len 0 > or if da dn out_ write-lock end
                out_ strlist_len 3 /
            end
        end
    end
end

# Where the dependency is, in the project's folder.
[*, dir:str | name:str] -> [* | own path:str]
word dep-folder let dir:str name:str in dir "deps/" path_join let deps:str in deps name str_cat deps str_free end end end

# What the project in the folder needs, as dep-lines gives it.
[* | folder:str] -> [* | own sl:List(str)]
word needs-of "project.sl" path_join let path:str in path dep-lines path str_free end end

# The dependencies of the project and those of each, as far as they are there: three strings each, as
# dep-lines gives them.
[* | project:str] -> [* | own sl:List(str)]
word all-deps
    2dup dep-lines 0 let project:str deps i in
        while i deps strlist_len < do
            project path_dir deps i strlist_get dep-folder let folder:str in folder needs-of folder str_free end let more in
                more strlist_len 3 / for k in
                    deps more k 3 * strlist_get triple-find 0 < if
                        3 for j in deps more k 3 * j + strlist_get strlist_push deps! end
                    end
                end
                more strlist_free
            end
            3 i+!
        end
        deps
    end
end

# The project file, or the driver ends: there is none.
[*] -> [*, addr:ptr | len:int]
word project-or-fail
    find-project not if 2drop "l2: no project.sl in this directory or a parent (l2 new NAME makes one)" fail end
end

# The project's dependencies fetched when deps/ lacks one.
[*, project:ptr | project_len:int] -> [*]
word auto-deps
    let pa pn in
        pa pn dep-lines
        let deps in
            0
            deps strlist_len 3 / for j in
                j 3 * deps swap strlist_get
                "deps/" 2swap str_cat let sub:str in
                    pa pn path_dir sub path_join let at:str in
                        at exists? not if drop 1 end
                        at str_free
                    end
                    sub str_free
                end
            end
            if pa pn 0 strlist_new sync-deps drop end
            deps strlist_free
        end
    end
end

# l2 deps: the dependencies checked out at l2.lock's commits; each listed.
[* | args:ptr] -> [* | code:int]
word cmd-deps
    strlist_len if "usage: l2 deps" fail end
    project-or-fail 2dup 0 strlist_new sync-deps drop
    path_dir "l2.lock" path_join lock-lines
    let locks in
        locks strlist_len 3 / for j in
            j 3 *
            let i in
                locks i strlist_get write_buf "  " write_buf
                locks i 2 + strlist_get short write_buf "  " write_buf
                locks i 1 + strlist_get puts
            end
        end
    end
    0
end command "deps"

# A dependency's default name: its URL's last part without ".git".
[*, url:ptr | url_len:int] -> [*, addr:ptr | len:int]
word url-name
    path_base
    2dup ".git" ends_with? if 4 - end
end

# l2 add URL [NAME] [--ref REF]: a dependency added to project.sl (and
# `flags "-I deps"`, and deps/ to .gitignore), then fetched.
[* | args:ptr] -> [* | code:int]
word cmd-add
    dup "--ref" take-option not if 2drop "" end
    let args ra rn in
        args strlist_len 1 < args strlist_len 2 > or if "usage: l2 add URL [NAME] [--ref REF]" fail end
        args 0 strlist_get
        args strlist_len 2 == if args 1 strlist_get else 2dup url-name end
        let ua un na nn in
            nn 0 == na nn "/" index_of 0 >= or if "l2 add: no name for the dependency (l2 add URL NAME)" fail end
            project-or-fail
            let pa pn in
                pa pn dep-lines na nn triple-find 0 >= if
                    "l2 add: " na nn str_cat " is a dependency already" str_cat fail
                end
                # (cloned first: a URL or REF that does not work changes nothing)
                pa pn path_dir na nn ua un ra rn 0 0 0 sync-dep str_free
                pa pn file_read if "l2 add: cannot read " pa pn str_cat fail end
                let ta tn in
                    # (the include path set before the first import: a flags
                    # pragma counts from where it is)
                    ta tn "-I deps" contains? not
                    ta tn lines tn 64 + strbuf_new
                    let need ls sb in
                        ls strlist_len for j in
                            j ls swap strlist_get
                            2dup trim "import " starts_with? need and if
                                sb "flags \"-I deps\"\n" strbuf_append drop 0 need!
                            end
                            sb -rot strbuf_append 10 strbuf_append_char drop
                        end
                        need if sb "flags \"-I deps\"\n" strbuf_append drop end
                        sb "# dep " strbuf_append na nn strbuf_append 32 strbuf_append_char ua un strbuf_append
                        rn if 32 strbuf_append_char ra rn strbuf_append end
                        10 strbuf_append_char
                        pa pn rot strbuf_str write_whole if "l2 add: cannot write " pa pn str_cat fail end
                        sb strbuf_free ls strlist_free
                    end
                    ta tn str_free
                end
                # (deps/ not in the repository: l2.lock names what to fetch)
                pa pn path_dir ".gitignore" path_join
                let ga gn in
                    # (one that is there and cannot be read stays as it is)
                    ga gn file_read let text:str err in
                        err 0 == err ENOENT neg == or if text "deps/" contains? else 1 end not if
                            ga gn text.len 0 == text "\n" ends_with? or if "deps/\n" else "\ndeps/\n" end file_append
                            if "l2 add: cannot write " ga gn str_cat eputs end
                        end
                        err not if text str_free end
                    end
                end
                pa pn 0 strlist_new sync-deps drop
                "added " na nn str_cat ": import " str_cat na nn str_cat "/FILE.sl" str_cat puts
            end
        end
    end
    0
end command "add"

# l2 remove NAME: the dependency's line gone, and its lock entry and
# deps/NAME unless another dependency needs it (and what only it needed).
[* | args:ptr] -> [* | code:int]
word cmd-remove
    dup strlist_len 1 != if "usage: l2 remove NAME" fail end
    0 strlist_get
    project-or-fail
    let na nn pa pn in
        pa pn dep-lines na nn triple-find 0 < if "l2 remove: no dependency named " na nn str_cat fail end
        pa pn file_read if "l2 remove: cannot read " pa pn str_cat fail end
        let ta tn in
            ta tn lines tn strbuf_new
            let ls sb in
                ls strlist_len for j in
                    j ls swap strlist_get
                    2dup trim 2dup "# dep " starts_with? if
                        6 - swap 6 + swap split_ws
                        dup 0 strlist_get na nn streq swap strlist_free
                    else
                        2drop 0
                    end
                    if 2drop else sb -rot strbuf_append 10 strbuf_append_char drop end
                end
                pa pn sb strbuf_str write_whole if "l2 remove: cannot write " pa pn str_cat fail end
                sb strbuf_free ls strlist_free
            end
            ta tn str_free
        end
        # (the lock written again with what is still needed: NAME stays when
        # another dependency needs it; deps/ keeps only what the lock names)
        pa pn 0 strlist_new sync-deps drop
        pa pn path_dir
        let da dn in
            da dn "l2.lock" path_join lock-lines da dn "deps" path_join
            let locks ea en in
                ea en listdir ignore
                let dl in
                    dl dl_len for j in
                        j dl swap dl_name
                        2dup locks -rot triple-find 0 < if ea en 2swap path_join let q:str in q rm_tree ignore q str_free end else 2drop end
                    end
                    dl dl_free
                end
            end
        end
        "removed " na nn str_cat puts
    end
    0
end command "remove"
