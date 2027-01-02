# audit - what the dependencies of a project can do outside of the program, and what an
# update changes: l2 audit, and what l2 update tells before it moves something
#
# The project is checked by the compiler (--check) with the plugin stdlib/plugins/audit.sl,
# which follows all calls and prints what it finds.  Code of the dependencies may run while it does, so
# the compiler is locked in (sandbox.sl): it can read the project and the system's programs, and has
# no network and nothing to write to but memory.
#
# For an update the same is done a second time, with the new commits in the place of the old ones.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import fmt.sl
import process.sl
import sandbox.sl
import plugins/registry.sl
import lang/short_circuit.sl

# ---------------------------------------------------------------------------
#  The report of the plugin
# ---------------------------------------------------------------------------

# One line of it, its parts.
struct AuditLine
    field kind str          # def, file, reach, use
    field dep str           # the dependency it is in
    field file str          # the file in the dependency (of a use: the file that uses it, its whole path)
    field line str
    field name str
    field when str          # of a reach: run or compile
    field what str          # what it reaches
    field way str           # of a reach the way, of a def its effect, of a use the word that uses it
end

struct AuditReport
    field lines ptr         # a dynamic array of AuditLine
    field errors str        # what the compiler said
    field code int          # and what it ended with
end

[*, r:AuditReport | i:int] -> [* | l:AuditLine]
word __au_line swap AuditReport.lines@ as List(any) swap da_get as AuditLine end

[* | r:AuditReport] -> [* | n:int]
word __au_lines AuditReport.lines@ as List(any) da_len end

# The path of a file under DEPS/ parted: the dependency and the file in it.
[*, path:str | deps:str] -> [*, dep:str | file:str]
word __au_parted
    let path:str deps:str in
        path deps starts_with? not if "" path ret end
        path.ptr deps.len + path.len deps.len - '/' cut_char
    end
end

# The project (a file) checked with what is in TREES (NAME, FOLDER pairs) in the place of its
# dependencies of these names.
[*, project:str | trees:List(str)] -> [* | r:AuditReport]
word __au_look
    let project:str trees in
        project path_dir let dir:str in
            dir "deps/" path_join let deps:str in
                sandbox_new sandbox_system "/tmp" 1000000000 sandbox_tmpfs
                root sandbox_show
                g_compiler @ 0 strlist_get realpath ignore path_dir sandbox_show
                dir sandbox_show
                dir "deps" path_join 1000000 sandbox_tmpfs
                let sb:Sandbox in
                    # (each dependency at its place, the new one where there is one)
                    dir "deps" path_join listdir if drop else let have in
                        have dl_len for i in
                            have i dl_name let name:str in
                                trees name __au_tree if 2drop else
                                    2drop deps name path_join let p:str in sb p p sandbox_show_at drop p str_free end
                                end
                            end
                        end
                    end end
                    trees strlist_len 2 / for i in
                        deps trees i 2 * strlist_get path_join let p:str in sb trees i 2 * 1 + strlist_get p sandbox_show_at drop p str_free end
                    end
                    g_compiler @ 0 strlist_get realpath ignore cmd_new
                    project cmd_arg "--check" cmd_arg "--no-cache" cmd_arg "-p" cmd_arg "audit=" deps str_cat cmd_arg
                    "NO_COLOR" "1" cmd_env dir cmd_cwd 300000 cmd_timeout sb cmd_sandbox
                    let cmd in
                        cmd cmd_capture let out:str err:str code in
                            code 0 < if "l2 audit: the compiler cannot be run locked in: " cmd cmd_error str_cat fail end
                            AuditReport.size halloc as AuditReport let r:AuditReport in
                                64 da_new r.lines! err r.errors! code r.code!
                                out lines let all in
                                    all strlist_len for i in r all i strlist_get deps __au_read end
                                end
                                cmd cmd_free sb sandbox_free
                                r
                            end
                        end
                    end
                end
            end end
    end
end

# The folder TREES has for the name.
[*, trees:List(str) | name:str] -> [*, tree:str | found:bool]
word __au_tree
    let trees name:str in
        trees strlist_len 2 / for i in
            trees i 2 * strlist_get name streq if trees i 2 * 1 + strlist_get 1 ret end
        end
        "" 0
    end
end

# A line of the plugin's added to the report; others (the program's own, printed while it is
# compiled) are left out.
[*, r:AuditReport, text:str | deps:str] -> [*]
word __au_read
    let r:AuditReport text:str deps:str in
        text '\t' split_char let p in
            p strlist_len let n in
                n 0 == if ret end
                p 0 strlist_get let kind:str in
                    AuditLine.size halloc as AuditLine let l:AuditLine in
                        l AuditLine.size memzero
                        kind l.kind!
                        kind "def" streq and-if n 6 == end if
                            p 1 strlist_get deps __au_parted l.file! l.dep!
                            p 2 strlist_get l.line! p 3 strlist_get l.name! p 4 strlist_get l.way! p 5 strlist_get l.what!
                        elif kind "reach" streq and-if n 7 == end if
                            p 1 strlist_get l.when! p 2 strlist_get l.what!
                            p 3 strlist_get deps __au_parted l.file! l.dep!
                            p 4 strlist_get l.line! p 5 strlist_get l.name! p 6 strlist_get l.way!
                        elif kind "file" streq and-if n 2 == end if
                            p 1 strlist_get deps __au_parted l.file! l.dep!
                        elif kind "use" streq and-if n 6 == end if
                            p 1 strlist_get l.name! p 2 strlist_get deps __au_parted 2drop l.dep!
                            p 3 strlist_get l.file! p 4 strlist_get l.line! p 5 strlist_get l.way!
                        else l hfree ret end
                        r.lines@ as List(any) l da_push r.lines!
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  What is told
# ---------------------------------------------------------------------------

# A way made short: its first two words, and its last.
[* | way:str] -> [* | own short:str]
word __au_short
    let way:str in
        way " > " split let p in
            p strlist_len let n in
                n 5 <= if way str_copy
                else 128 strbuf_new p 0 strlist_get strbuf_append " > " strbuf_append p 1 strlist_get strbuf_append " > ... > " strbuf_append
                    p n 1 - strlist_get strbuf_append strbuf_detach end
            end
            p strlist_free
        end
    end
end

# The words of the dependency that reach a kind of thing WHEN, a line for each, five at most unless ALL.
[*, r:AuditReport, dep:str, when:str | all:bool] -> [* | n:int]
word __au_tell_reach
    0 0 let r:AuditReport dep:str when:str all told same in "" let last:str in
        r __au_lines for i in
            r i __au_line let l:AuditLine in
                l.kind@ "reach" streq l.dep@ dep streq and l.when@ when streq and if
                    l.what@ last streq not if
                        same 5 > all not and if same 5 - "                    and %d more\n" printf end
                        l.what@ last! 0 same!
                        l.what@ "    %-15s " printf
                    elif same 5 < all or if "                    " write_buf end
                    1 same+! 1 told+!
                    same 5 <= all or if
                        all if l.way@ str_copy else l.way@ __au_short end let way:str in
                            l.name@ way streq if l.name@ write_buf else l.name@ way "%s: %s" printf end
                            l.file@ l.line@ "  (%s:%s)\n" printf
                            way str_free
                        end
                    end
                end
            end
        end
        same 5 > all not and if same 5 - "                    and %d more\n" printf end
        told
    end end
end

# The lines of the dependency's used files that are run, or that give the compiler options, while the
# program is compiled: FILE:LINE: TEXT each.
[*, r:AuditReport, dep:str | tree:str] -> [* | own sl:List(str)]
word __au_compiling
    strlist_new let r:AuditReport dep:str tree:str found in
        r __au_lines for i in
            r i __au_line let l:AuditLine in
                l.kind@ "file" streq and-if l.dep@ dep streq end if
                    tree l.file@ path_join let path:str in path file_read path str_free end if 2drop else let text:str in
                        text lines let all in
                            all strlist_len for k in
                                all k strlist_get trim let line:str in
                                    line "compile-time " starts_with? line "flags " starts_with? or if
                                        found l.file@ k 1 + line "%s:%d: %s" sprintf strlist_push found!
                                    end
                                end
                            end
                            all strlist_free
                        end
                        text str_free
                    end end
                end
            end
        end
        found
    end
end

# How many lines of the kind the dependency has.
[*, r:AuditReport, dep:str | kind:str] -> [* | n:int]
word __au_count
    0 let r:AuditReport dep:str kind:str n in
        r __au_lines for i in r i __au_line let l:AuditLine in l.kind@ kind streq l.dep@ dep streq and if 1 n+! end end end
        n
    end
end

# One dependency told of.
[*, r:AuditReport, dep:str, commit:str, tree:str | all:bool] -> [*]
word __au_tell
    let r:AuditReport dep:str commit:str tree:str all in
        r dep "file" __au_count let files in
            dep commit short "%s  %s  " printf
            files 0 == if "no file of it is in the program" puts ret end
            files r dep "def" __au_count let words_ in
                files 1 == if "1 file" write_buf drop else "%d files" printf end
                words_ 1 == if ", 1 definition" puts else words_ ", %d definitions\n" printf end
            end
        end
        r dep "run" all __au_tell_reach 0 == if "    reaches nothing outside of the program" puts end
        r dep tree __au_compiling let at in
            0 r __au_lines for i in r i __au_line let l:AuditLine in l.kind@ "reach" streq l.dep@ dep streq and l.when@ "compile" streq and if drop 1 end end end
            at strlist_len or if
                "  while the program is compiled:" puts
                r dep "compile" all __au_tell_reach drop
                at strlist_len for i in "    runs            " write_buf at i strlist_get puts end
            end
            at strlist_free
        end
    end
end

# ---------------------------------------------------------------------------
#  What an update changes
# ---------------------------------------------------------------------------

# An effect without the names of its values: `[*, a:int | own s:str]` is `[*, int | own str]`.
[* | effect:str] -> [* | own types:str]
word __au_types
    let effect:str in
        effect.len strbuf_new effect split_ws let sb parts in
            parts strlist_len for i in
                i if sb ' ' strbuf_append_char drop end
                parts i strlist_get let p:str in
                    p "[*" starts_with? if sb p strbuf_append drop else
                        p ':' cut_char let name:str type:str in
                            sb type.len if type else name end strbuf_append drop
                        end
                    end
                end
            end
            parts strlist_free sb strbuf_detach
        end
    end
end

# The definition of that name in the dependency (0: none).
[*, r:AuditReport, dep:str | name:str] -> [* | l:AuditLine]
word __au_def
    let r:AuditReport dep:str name:str in
        r __au_lines for i in
            r i __au_line let l:AuditLine in
                l.kind@ "def" streq and-if l.name@ name streq l.dep@ dep streq and end if l ret end
            end
        end
        0 as AuditLine
    end
end

# Whether a word of the dependency reaches that kind of thing.
[*, r:AuditReport, dep:str, when:str | what:str] -> [* | bool]
word __au_reaches?
    let r:AuditReport dep:str when:str what:str in
        r __au_lines for i in
            r i __au_line let l:AuditLine in
                l.kind@ "reach" streq and-if l.what@ what streq l.when@ when streq and l.dep@ dep streq and end if 1 ret end
            end
        end
        0
    end
end

# What the new version takes from the program: the words it uses that are gone or have
# another effect.  How many.
[*, old:AuditReport, new:AuditReport | dep:str] -> [* | n:int]
word __au_tell_broken
    0 let old:AuditReport new:AuditReport dep:str n in
        old __au_lines for i in
            old i __au_line let u:AuditLine in
                u.kind@ "use" streq and-if u.dep@ dep streq end if
                    old dep u.name@ __au_def new dep u.name@ __au_def let was:AuditLine is:AuditLine in
                        is 0 == if
                            u.name@ u.way@ u.file@ path_base u.line@ "    %s is gone; %s uses it (%s:%s)\n" printf 1 n+!
                        elif was 0 != if
                            was.way@ __au_types is.way@ __au_types let a:str b:str in
                                a b streq not if
                                    u.name@ was.way@ is.way@ u.way@ u.file@ path_base u.line@ "    %s was %s and is %s; %s uses it (%s:%s)\n" printf 1 n+!
                                end
                                a str_free b str_free
                            end
                        end
                    end
                end
            end
        end
        n
    end
end

# The text of a line FILE:LINE: TEXT.
[* | at:str] -> [* | text:str]
word __au_text let at:str in at ": " index_of 2 + let i in at.ptr i + at.len i - end end end

# What the new version can do that the old one could not, and what it runs while compiling
# that the old one did not.
[*, old:AuditReport, new:AuditReport, dep:str, old_tree:str | new_tree:str] -> [*]
word __au_tell_added
    strlist_new let old:AuditReport new:AuditReport dep:str old_tree:str new_tree:str told in
        new __au_lines for i in
            new i __au_line let l:AuditLine in
                l.kind@ "reach" streq and-if l.dep@ dep streq end and-if old dep l.when@ l.what@ __au_reaches? not end if
                    l.when@ l.what@ str_cat let key:str in
                        told key strlist_contains? not if
                            told key strlist_push told!
                            l.way@ __au_short let way:str in
                                l.when@ "compile" streq if "    while compiling it now reaches" else "    it now reaches" end l.what@ l.name@
                                l.name@ l.way@ streq if "" else way end l.file@ l.line@
                                "%s %s: %s > %s (%s:%s)\n" printf
                                way str_free
                            end
                        end
                    end
                end
            end
        end
        told strlist_free
        old dep old_tree __au_compiling new dep new_tree __au_compiling let a b in
            b strlist_len for i in
                # (FILE:LINE: TEXT; a line that only moved is none)
                b i strlist_get __au_text let text:str in
                    0 a strlist_len for k in a k strlist_get __au_text text streq if drop 1 end end
                    not if b i strlist_get "    while compiling it now runs %s\n" printf end
                end
            end
            a strlist_free b strlist_free
        end
    end
end

# The dependencies that are to have another commit, and their new files: NAME, FOLDER and COMMIT of each.
# NAMES: only these, when there are any.  Fetches them; the folders are made in TMP.
[*, project:str, names:List(str) | tmp:str] -> [* | own news:List(str)]
word __au_news
    strlist_new let project:str names tmp:str news in
        project path_dir project all-deps let dir:str deps in
            deps strlist_len 3 / for i in
                deps i 3 * strlist_get let name:str in
                    names strlist_len 0 == names name strlist_contains? or if
                        # (the list keeps its texts as they are: what goes into it is not freed)
                        dir name dep-folder tmp name path_join let at:str to:str in
                            defer at str_free end
                            at git-in "fetch" strlist_push "--quiet" strlist_push "--tags" strlist_push "origin" strlist_push
                            git-fails? if "l2: cannot fetch " name str_cat fail end
                            at deps i 3 * 2 + strlist_get ref-commit not if "l2: " name str_cat ": no '" str_cat deps i 3 * 2 + strlist_get str_cat "'" str_cat fail end
                            at "HEAD" rev-commit drop let new:str old:str in
                                defer old str_free end
                                new old streq if new str_free to str_free else
                                    at new to __au_checkout
                                    news name strlist_push to strlist_push new strlist_push news!
                                end
                            end
                        end
                    end
                end
            end
            # (what the new versions need and the project has not)
            0 let k in
                while k news strlist_len < do
                    news k 1 + strlist_get needs-of let more in
                        defer more strlist_free end
                        more strlist_len 3 / for i in
                            more i 3 * strlist_get let name:str in
                                tmp name path_join dir name dep-folder let to:str at:str in
                                    at exists? to exists? or at str_free if to str_free else
                                        strlist_new "clone" strlist_push "--quiet" strlist_push "--no-checkout" strlist_push more i 3 * 1 + strlist_get strlist_push to strlist_push
                                        git-fails? if "l2: cannot clone " more i 3 * 1 + strlist_get str_cat fail end
                                        to more i 3 * 2 + strlist_get ref-commit not if "l2: " name str_cat ": no '" str_cat more i 3 * 2 + strlist_get str_cat "'" str_cat fail end
                                        let commit:str in
                                            to git-in "checkout" strlist_push "--quiet" strlist_push "--detach" strlist_push commit strlist_push git-fails? drop
                                            news name strlist_push to strlist_push commit strlist_push news!
                                        end
                                    end
                                end
                            end
                        end
                    end
                    3 k+!
                end
            end
        end
        news
    end
end

# The files of a clone's commit in a folder of their own.
[*, clone:str, commit:str | to:str] -> [*]
word __au_checkout
    let clone:str commit:str to:str in
        strlist_new "clone" strlist_push "--quiet" strlist_push "--shared" strlist_push "--no-checkout" strlist_push clone strlist_push to strlist_push
        git-fails? if "l2: cannot copy " clone str_cat fail end
        to git-in "checkout" strlist_push "--quiet" strlist_push "--detach" strlist_push commit strlist_push
        git-fails? if "l2: cannot check out " commit str_cat fail end
    end
end

# What the new versions change, told.  How much of it the program does not work with.
[*, project:str | news:List(str)] -> [* | n:int]
word __au_tell_news
    0 let project:str news n in
        project strlist_new __au_look
        strlist_new news strlist_len 3 / for i in news i 3 * strlist_get strlist_push news i 3 * 1 + strlist_get strlist_push end project rot __au_look
        project path_dir let old:AuditReport new:AuditReport dir:str in
            news strlist_len 3 / for i in
                news i 3 * strlist_get news i 3 * 1 + strlist_get news i 3 * 2 + strlist_get let name:str tree:str commit:str in
                    dir name dep-folder let at:str in
                        defer at str_free end
                        at exists? if
                            at "HEAD" rev-commit drop let from:str in name from short commit short "%s  %s -> %s\n" printf from str_free end
                            new __au_lines if old new name __au_tell_broken n+! end
                            old new name at tree __au_tell_added
                        else name commit short "%s  %s (new: another one needs it)\n" printf end
                    end
                end
            end
            new.code@ 0 != and-if old.code@ 0 == end if
                "the program does not compile with this:" puts new.errors@ write_buf 1 n+!
            end
        end
        n
    end
end

# l2 audit [--all] [--update] [NAME...]: what the dependencies can do, or what an update would change.
[* | args:ptr] -> [* | code:int]
word cmd-audit
    dup compiler-cmd dup "--all" take-flag over "--update" take-flag
    project-or-fail let names all update project:str in
        project auto-deps
        names project __au_known
        project all-deps dup strlist_len 0 == swap strlist_free if "the project has no dependencies" puts 0 ret end
        sandbox_works? not if
            "l2 audit: the compiler cannot be locked in here, and code of the dependencies may run while it reads them: " 2swap str_cat fail
        end 2drop
        update if names project cmd-audit-update ret end
        project strlist_new __au_look project path_dir let r:AuditReport dir:str in
            r.code@ if
                r __au_lines if "l2 audit: the program does not compile; what follows may not be all" else "l2 audit: the program does not compile" end eputs
                r.errors@ ewrite_buf r __au_lines 0 == if 1 ret end
            end
            dir "l2.lock" path_join lock-lines let locks in
                locks strlist_len 3 / for i in
                    locks i 3 * strlist_get let name:str in
                        names strlist_len 0 == names name strlist_contains? or if
                            r name locks i 3 * 2 + strlist_get dir name dep-folder let at:str in at all __au_tell at str_free end
                        end
                    end
                end
            end
            r.code@ 0 !=
        end
    end
end command "audit"

[*, names:List(str) | project:str] -> [* | code:int]
word cmd-audit-update
    "l2-audit-" mkdtemp if "l2 audit: cannot make a folder for temporary files" fail end
    let names project:str tmp:str in
        project names tmp __au_news let news in
            news strlist_len if project news __au_tell_news 0 != else "nothing newer" puts 0 end
        end
        tmp rm_tree ignore
    end
end

# An error for a name the project has no dependency of.
[*, names:List(str) | project:str] -> [*]
word __au_known
    all-deps let names deps in
        names strlist_len for i in
            deps names i strlist_get triple-find 0 < if "l2: no dependency named " names i strlist_get str_cat fail end
        end
        deps strlist_free
    end
end

# l2 update [--anyway] [NAME...]: the dependencies (those named) at their REF's newest commit.  What
# that changes is told first; when the program does not work with it, nothing is moved without --anyway.
[* | args:ptr] -> [* | code:int]
word cmd-update
    dup compiler-cmd dup "--anyway" take-flag
    project-or-fail let names anyway project:str in
        project auto-deps
        names project __au_known
        sandbox_works? -rot str_free if
            "l2-update-" mkdtemp if "l2 update: cannot make a folder for temporary files" fail end let tmp:str in
                project names tmp __au_news let news in
                    news strlist_len if project news __au_tell_news else 0 end
                end
                tmp rm_tree ignore
            end
            anyway not and if "l2 update: nothing is changed; l2 update --anyway moves them" eputs 1 ret end
        end
        project 1 names sync-deps drop
    end
    0
end command "update"
