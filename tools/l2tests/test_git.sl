# git.sl: what it reads of repositories that the git program makes is compared with what git says
# of them (log, ls-tree, cat-file, rev-parse, diff-tree), in every form they may have on the
# disk; histories made at random; and damaged files, which must end in errors.
#
#   tools/l2tests/run.sh tools/l2tests/test_git.sl

import ./support.sl
import hash.sl
import fmt.sl
import rand.sl
import compress.sl
import git.sl

# What every git here gets: no settings of the machine's, and a clock of its own (tick: a
# minute later).
const SETUP "set -e
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME='Ann Żuk' GIT_AUTHOR_EMAIL=ann@example.org GIT_COMMITTER_NAME='Bob B. Bo' GIT_COMMITTER_EMAIL=bob@example.org
T=1700000000
tick() { T=$((T+${1:-60})); GIT_AUTHOR_DATE=\"$T +0130\"; GIT_COMMITTER_DATE=\"$((T+5)) -0800\"; export GIT_AUTHOR_DATE GIT_COMMITTER_DATE; }
save() { tick; git add -A; git commit -qm \"$1\"; }
tick
"

# A work tree \"work\" with much of what there can be.
const WORK "git init -q -b main work
cd work
seq 1 400 > a.txt; mkdir -p dir/deep foo; echo one > dir/deep/file; echo x > 'sp ace'; echo z > żółw
echo f > foo.c; echo f > foo-; echo f > foo/x; printf 'tab' > 'a	b'; printf 'n' > 'new
line'; echo d > ./-dash; printf 'no newline' > 'q\"uote'; ln -s dir/deep/file link; : > empty
save 'first line
second line

body
'
for i in 1 2 3 4 5 6 7 8 9; do sed -i \"${i}0s/.*/line $i/\" a.txt; echo $i >> dir/deep/file; save \"change $i\"; done
chmod +x foo.c; save 'can be run'
git rm -rq foo; echo now a file > foo; save 'a folder is a file'
rm foo foo-; mkdir foo- foo; echo 1 > foo/x; echo 2 > foo-/y; save 'and the other way'
rm link; echo no link > link; save 'a link is a file'
git update-index --add --cacheinfo 160000,0123456789012345678901234567890123456789,sub
tick; git commit -qm 'a submodule'
mkdir sub
git tag light; git tag -a v1 -m 'version one
with more'; git tag -a v1-again -m 'a tag of a tag' v1 2>/dev/null
git tag a-tree 'HEAD^{tree}'; git tag a-file HEAD:a.txt; git tag -a big-file -m f HEAD:a.txt
git checkout -q -b side HEAD~4; echo side > dir/side; save side; echo more >> dir/side; save 'side two'
git checkout -q -b other HEAD~6; echo other > other; save other
git checkout -q main
tick; git merge -q --no-ff -m 'merge side' side
echo a >> a.txt; save 'after the merge'
tick; git merge -q -s ours -m 'merge, ours' other
git checkout -q -b evil HEAD~1; echo evil >> dir/side; save evil
git checkout -q main; echo main >> dir/side; save main
tick; git merge -q evil >/dev/null 2>&1 || true; echo both > dir/side; git add dir/side; git commit -qm 'a merge of its own'
git checkout -q -b octo1 HEAD~1; echo 1 > o1; save o1
git checkout -q -b octo2 HEAD~2; echo 2 > o2; save o2
git checkout -q -b octo3 HEAD~3; echo 3 > o3; save o3
git checkout -q main; tick; git merge -q -m octopus octo1 octo2 octo3
git checkout -q --orphan alone; git rm -rfq --cached .; git clean -fdxq; echo alone > alone; save alone
git checkout -q main; tick; git merge -q --allow-unrelated-histories -m 'two roots' alone
git rm -q empty; save 'one less'
git commit -q --allow-empty -m 'nothing changed'
git update-ref refs/remotes/origin/main side; git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
git symbolic-ref refs/heads/nowhere refs/heads/not-there
git branch topic/one; git branch topic/two side
cd ..
"

# Runs the script in the scratch directory.
[* | script:str] -> [*]
word shell
    let script:str in
        have-git
        scratch "sh" _sup_command "-c" cmd_arg SETUP script str_cat cmd_arg run
        code 0 != if "the script failed: " err str_cat fail-test end
    end
end

[*] -> [*]
word have-git "git" have? not if "git is not installed" skip-test end end

# What git says, run in the folder DIR of the scratch directory (a shell's words).
[*, dir:str | args:str] -> [* | text:str]
word says
    let dir:str args:str in
        "cd " dir str_cat "\nunset GIT_COMMITTER_DATE\ngit " str_cat args str_cat shell
        out str_copy
    end
end

[* | err:Err] -> [*]
word fine let err in err if "git.sl: " err git_error str_cat fail-test end end end

[* | dir:str] -> [* | g:Git]
word opened scratch-path git_open fine end

[*, sb:ptr | id:GitId] -> [* | sb:ptr]
word put-id git_id_append end

[* | ids:List(GitId)] -> [* | text:str]
word id-lines
    256 strbuf_new let ids:List(GitId) sb in
        ids foreach let id:GitId in sb id put-id '\n' strbuf_append_char drop end end
        ids da_free
        sb strbuf_detach
    end
end

[*, sb:ptr | mode:int] -> [* | sb:ptr]
word put-mode let mode in mode 8 int>base 6 '0' pad_left strbuf_append end end

# ---------------------------------------------------------------------------
#  All of a repository beside git's
# ---------------------------------------------------------------------------

# Every object: its kind and size, and its bytes by the id, which is their SHA-1.
[*, g:Git | dir:str] -> [*]
word same-objects
    let g:Git dir:str in
        dir "cat-file --batch-all-objects --batch-check" says lines let all:List(str) in
            all strlist_len 5 > assert-true
            all foreach let line:str in
                line ' ' cut_char let id:str about:str in
                    g id git_find fine let it in
                        g it git_stat fine let kind size in
                            64 strbuf_new kind GitKind.name strbuf_append " " strbuf_append size strbuf_append_int strbuf_detach about assert-str=
                            g it git_object fine let o:GitObject in
                                o.kind@ kind assert= o.size@ size assert=
                                64 size + strbuf_new about strbuf_append 0 strbuf_append_char o git_data strbuf_append let sb in
                                    sb strbuf_str 64 halloc sha1_hex id assert-str=
                                    sb strbuf_free
                                end
                                o git_object_free
                            end
                        end
                    end
                end
            end end
        end
    end
end

[*, g:Git | dir:str] -> [*]
word same-refs
    let g:Git dir:str in
        3 for i in
            i match [0] => "refs/heads/" [1] => "refs/tags/" [_] => "refs/" end let prefix:str in
                dir "for-each-ref --format='%(objectname) %(refname) %(symref)' " prefix str_cat " 2>/dev/null" str_cat says let want:str in
                    g prefix git_refs fine let refs:GitRefs in
                        256 strbuf_new let sb in
                            refs foreach let r:GitRef in
                                sb r.id@ put-id " " strbuf_append r.name@ strbuf_append " " strbuf_append r.target@ strbuf_append '\n' strbuf_append_char drop
                                r.name@ prefix r.short@ str_cat assert-str=
                                r.peeled@ if
                                    g r.id@ git_tag fine let t:GitTag in
                                        t.target_kind@ GitKind.tag != if r.peeled@ git_id_text t.target@ git_id_text assert-str= end
                                        t git_tag_free
                                    end
                                end
                            end end
                            sb strbuf_str want assert-str=
                        end
                        refs git_refs_free
                    end
                end
            end
        end
        dir "symbolic-ref -q HEAD || true" says let want:str in g git_head fine want trim assert-str= end
    end
end

# Each of the names (a line each) stands for what `git rev-parse` says ("": for nothing).
[*, g:Git, dir:str | names:str] -> [*]
word same-names
    let g:Git dir:str names:str in
        "names" names write-scratch let file:str in
            "cd " dir str_cat "\nwhile read -r n; do git rev-parse --verify -q \"$n\" 2>/dev/null || echo; done < " str_cat file str_cat shell
        end
        out names lines let want:str all:List(str) in
            256 strbuf_new let sb in
                all foreach let name:str in
                    g name git_find let id err in
                        err as int is? [0 | GIT_NOT_FOUND | GIT_AMBIGUOUS] assert-true
                        err 0 == if sb id put-id drop end
                        sb '\n' strbuf_append_char drop
                    end
                end end
                sb strbuf_str want assert-str=
            end
        end
    end
end

[*, sb:ptr | who:GitPerson] -> [* | sb:ptr]
word put-person
    let who:GitPerson in
        who.name@ strbuf_append '\n' strbuf_append_char who.email@ strbuf_append '\n' strbuf_append_char
        who.time@ strbuf_append_int ' ' strbuf_append_char
        who.zone@ 0 < if '-' else '+' end strbuf_append_char
        who.zone@ abs let m in m 60 / 100 * m 60 % + int>str 4 '0' pad_left strbuf_append end
        '\n' strbuf_append_char
    end
end

# What the commits that any ref leads to say of themselves, their trees, and what each has
# different from the one before it in the list.
[*, g:Git | dir:str] -> [*]
word same-commits
    let g:Git dir:str in
        dir "log --all --format=%H" says lines let all:List(str) in
            dir "log --all --date=raw --format='%H%n%T%n%P%n%an%n%ae%n%ad%n%cn%n%ce%n%cd%n%B%x01'" says let want:str in
                1024 strbuf_new let sb in
                    all foreach let hex:str in
                        g g hex git_find fine git_commit fine let c:GitCommit in
                            sb c.id@ put-id '\n' strbuf_append_char c.tree@ put-id '\n' strbuf_append_char drop
                            c.parent_count@ for i in sb i if ' ' strbuf_append_char end c i git_parent put-id drop end
                            sb '\n' strbuf_append_char
                            c.author.addr as GitPerson put-person c.committer.addr as GitPerson put-person
                            c.message@ strbuf_append "\x01\n" strbuf_append drop
                            c git_subject c.message@ '\n' cut_char 2drop assert-str=
                            c git_commit_free
                        end
                    end end
                    sb strbuf_str want assert-str=
                end
            end
            "0000000000000000000000000000000000000000" let before:str in
                all foreach let hex:str in
                    g hex git_find fine let id in
                        dir "ls-tree -r -z " hex str_cat says let want:str in
                            g 0 as GitId id 100000 git_diff fine let c:GitChanges in
                                1024 strbuf_new let sb in
                                    c.more@ 0 assert=
                                    c foreach let x:GitChange in
                                        x.what@ GitWhat.added assert= x.old_mode@ 0 assert= x.old_id@ 0 assert=
                                        sb x.new_mode@ put-mode x.new_mode@ 0o160000 == if " commit " else " blob " end strbuf_append
                                        x.new_id@ put-id '\t' strbuf_append_char x.path@ strbuf_append 0 strbuf_append_char drop
                                    end end
                                    sb strbuf_str want assert-str=
                                end
                                c git_changes_free
                            end
                        end
                        dir "ls-tree -z " hex str_cat says let want:str in
                            g id git_tree fine let t:GitTree in
                                1024 strbuf_new let sb in
                                    t foreach let e:GitEntry in
                                        sb e.mode@ put-mode ' ' strbuf_append_char e.kind@ GitKind.name strbuf_append ' ' strbuf_append_char
                                        e.id@ put-id '\t' strbuf_append_char e.name@ strbuf_append 0 strbuf_append_char drop
                                    end end
                                    sb strbuf_str want assert-str=
                                end
                                t git_tree_free
                            end
                        end
                        before "00" starts_with? not if g dir before hex same-diff end
                        hex before!
                    end
                end end
            end
        end
    end
end

# What is different between two commits.
[*, g:Git, dir:str, old:str | new:str] -> [*]
word same-diff
    let g:Git dir:str old:str new:str in
        dir "diff-tree -r -z --no-renames --no-abbrev " old str_cat " " str_cat new str_cat says " T\0" " M\0" replace let want:str in
            g g old git_find fine g new git_find fine 100000 git_diff fine let c:GitChanges in
                1024 strbuf_new let sb in
                    c foreach let x:GitChange in
                        sb ':' strbuf_append_char x.old_mode@ put-mode ' ' strbuf_append_char x.new_mode@ put-mode ' ' strbuf_append_char
                        x.old_id@ if x.old_id@ put-id else "0000000000000000000000000000000000000000" strbuf_append end ' ' strbuf_append_char
                        x.new_id@ if x.new_id@ put-id else "0000000000000000000000000000000000000000" strbuf_append end
                        x.what@ match [GitWhat.added] => " A" [GitWhat.deleted] => " D" [_] => " M" end strbuf_append 0 strbuf_append_char
                        x.path@ strbuf_append 0 strbuf_append_char drop
                    end end
                    sb strbuf_str want assert-str=
                end
                c git_changes_len let n in
                    c git_changes_free
                    n 1 > if
                        g g old git_find fine g new git_find fine n 1 - git_diff fine let c:GitChanges in
                            c.more@ 1 assert= c git_changes_len n 1 - assert= c git_changes_free
                        end
                    end
                end
            end
        end
    end
end

# The path as git takes it, whatever is in it.
[* | path:str] -> [* | text:str]
word quoted
    let path:str in path.len 0 == if "" else " -- ':(literal)" path "'" "'\\''" replace str_cat "'" str_cat end end
end

# The history of each path (a 0 after each) from the start, and the last commit for each
# entry of the folders among them.
[*, g:Git, dir:str, start:str | paths:str] -> [*]
word same-history
    let g:Git dir:str start:str paths:str in
        paths 0 split_char "" strlist_push let all:List(str) in
            all foreach let path:str in
                dir "log --format=%H " start str_cat path quoted str_cat says let want:str in
                    g g start git_find fine path 1000000 git_log fine id-lines want assert-str=
                    g g start git_find fine path 3 git_log fine let few:List(GitId) in
                        want few da_len 41 * str_take few id-lines assert-str=
                    end
                end
                g g start git_find fine path git_entry let e:GitEntry err in
                    err 0 != if err as int GIT_NOT_FOUND assert= continue end
                    e.kind@ GitKind.tree != if e git_entry_free continue end
                    g e.id@ git_tree fine g g start git_find fine path git_last_commits fine let t:GitTree ids:List(GitId) in
                        ids da_len t.count@ assert=
                        t foreach i in
                            let x:GitEntry in
                                path.len if path "/" str_cat else "" end x.name@ str_cat let full:str in
                                    dir "log -1 --format=%H " start str_cat full quoted str_cat says trim ids i da_get git_id_text assert-str=
                                end
                            end
                        end
                        t git_tree_free ids da_free
                    end
                    e git_entry_free
                end
            end end
        end
    end
end

[*, s:str | n:int] -> [* | head:str]
word str_take let s:str n in s.ptr n s.len min end end

# The commits from several starts at once.
[*, g:Git, dir:str, starts:str | path:str] -> [*]
word same-walk
    let g:Git dir:str starts:str path:str in
        dir "log --format=%H " starts str_cat path quoted str_cat says let want:str in
            g path git_walk let w:GitWalk in
                starts split_ws foreach let name:str in w g name git_find fine git_walk_from fine end end
                1024 strbuf_new let sb in
                    begin
                        w git_walk_next fine let id in
                            id 0 == if break end
                            sb id put-id '\n' strbuf_append_char drop
                        end
                    again
                    sb strbuf_str want assert-str=
                end
                w git_walk_free
            end
        end
    end
end

const NAMES "HEAD
@
main
side
light
v1
v1-again
tags/v1
heads/main
refs/heads/main
refs/tags/v1
origin
origin/main
origin/HEAD
remotes/origin/main
topic/one
a-tree
a-file
nowhere
not-there
topic
config
../config
refs/heads/../../config
refs/heads
v1.lock
abcd
0123
"

# A small one, for what is done to it thousands of times.
const SMALL "git init -q -b main small
cd small
seq 1 400 > a.txt; mkdir -p dir/deep; echo one > dir/deep/file; echo x > 'sp ace'; save first
for i in 1 2 3 4 5 6 7 8; do sed -i \"${i}0s/.*/line $i/\" a.txt; echo $i >> dir/deep/file; save $i; done
git tag -a v1 -m one; git checkout -q -b side HEAD~3; echo side > dir/side; save side; echo more >> dir/side; save 'side 2'
git checkout -q main; tick; git merge -q --no-ff -m merge side; git update-ref refs/remotes/origin/main side
cd ..
git clone -q --bare small loose.git; git clone -q --bare small packed.git
cd packed.git; git gc -q; git commit-graph write --reachable 2>/dev/null; cd ..
"

# All that there is of it is the same as git says.
[* | dir:str] -> [*]
word same
    depth let dir:str cells in
        dir opened let g:Git in
            halloc_count drop
            g dir same-refs
            g dir NAMES same-names
            g dir same-objects
            g dir same-commits
            # (all paths there ever were, and their folders)
            dir "log --all --format= --name-only -z -m -r --root --no-renames | sort -zu" says let paths:str in
                g dir "HEAD" paths "dir\0dir/deep\0foo\0foo/\0not/there\0dir/deep/file/x\0topic\0foo-\0" str_cat same-history
            end
            g dir "HEAD side" "" same-walk
            g dir "side" "" same-walk
            g dir "evil octo1 main side other" "" same-walk
            g dir "evil octo1 side other" "dir" same-walk
            g dir "octo3 alone side" "a.txt" same-walk
            g git_close
        end
        depth 2 + cells assert=
    end
end

# ---------------------------------------------------------------------------
#  The forms a repository has on the disk
# ---------------------------------------------------------------------------

test "each object in a file of its own"
    WORK shell "work" same
end

test "packed by git gc, with packed refs and a commit-graph file"
    WORK "cd work; git gc -q; test -f .git/packed-refs; git commit-graph write --reachable 2>/dev/null; test ! -d .git/objects/info/commit-graphs" str_cat shell
    "work" same
    "work" opened let g:Git in g.graph_count_@ 20 > assert-true g git_close end
end

test "packed without a commit-graph file, in long chains"
    WORK "cd work; git repack -qadf --depth=50 --window=50; rm -f .git/objects/info/commit-graph" str_cat shell
    "work" same
end

test "a bare repository"
    WORK "git clone -q --bare work bare.git" str_cat shell
    "bare.git" same
end

test "differences from an object that is named by its id"
    WORK "cd work; git -c repack.useDeltaBaseOffset=false repack -qadf --depth=50" str_cat shell
    "work" same
end

test "a pack's index of version 1"
    WORK "cd work; git -c pack.indexVersion=1 repack -qadf" str_cat shell
    "work" same
end

test "an index with places of 64 bits"
    WORK "cd work; git repack -qadf; p=$(ls .git/objects/pack/*.pack); rm -f ${p%.pack}.idx ${p%.pack}.rev; git index-pack --index-version=2,0x40 $p >/dev/null" str_cat shell
    "work" same
end

test "several packs, one index for all of them, and files of their own beside"
    WORK "cd work; git repack -qd; for i in 1 2 3; do echo $i > p$i; save p$i; git repack -qd; done; echo 4 > p4; save p4; git multi-pack-index write 2>/dev/null; test -f .git/objects/pack/multi-pack-index" str_cat shell
    "work" same
end

test "objects that are another repository's"
    WORK "git clone -q --shared work second; cd second; git branch side origin/side; git branch other origin/other; git branch evil origin/evil; for i in 1 2 3; do git branch octo$i origin/octo$i; done; git branch alone origin/alone; echo 1 > more; save more
cd ..; git clone -q --shared second third; cd third; git branch side origin/side; git branch other origin/other; git branch evil origin/evil; for i in 1 2 3; do git branch octo$i origin/octo$i; done; git branch alone origin/alone; echo 2 > even; save even
# (each of the two borrows from the other, and one that is not there)
echo ../../../third/.git/objects >> ../second/.git/objects/info/alternates; echo /not/there >> .git/objects/info/alternates" str_cat shell
    "third" same
end

test "a work tree beside the first one"
    WORK "cd work; git worktree add -q ../beside side 2>/dev/null; cd ../beside; echo here > here; save here; git update-ref refs/worktree/mine HEAD; git update-ref refs/bisect/bad HEAD~1; cd ../work; git update-ref refs/bisect/bad HEAD" str_cat shell
    "beside" same
    "work" same
end

test "HEAD is a commit"
    WORK "cd work; git checkout -q --detach HEAD~2" str_cat shell
    "work" same
end

test "a repository without the older commits"
    WORK "git clone -q --depth 3 --no-single-branch file://$PWD/work less; cd less; for b in side other evil octo1 octo2 octo3 alone; do git branch $b origin/$b; done; git commit-graph write --reachable 2>/dev/null || true" str_cat shell
    "less" same
end

test "a commit-graph in several files is passed by"
    WORK "cd work; git repack -qad; git commit-graph write --reachable --split 2>/dev/null; echo 1 > x; save x; git commit-graph write --reachable --split=no-merge 2>/dev/null; test -f .git/objects/info/commit-graphs/commit-graph-chain" str_cat shell
    "work" same
end

test "a repository without a commit"
    "git init -q -b trunk new; git init -q --bare none.git" shell
    "new" opened let g:Git in
        g git_head fine "refs/heads/trunk" assert-str=
        g "HEAD" git_find let id err in err as int GIT_NOT_FOUND assert= end
        g "refs/" git_refs fine let refs:GitRefs in refs git_refs_len 0 assert= refs git_refs_free end
        g "1234" git_find nip as int GIT_NOT_FOUND assert=
        g git_close
    end
    "none.git" opened git_close
end

test "what came after the repository was opened is found"
    WORK "cd work; git repack -qad" str_cat shell
    "work" opened let g:Git in
        g g "HEAD" git_find fine "" 5 git_log fine da_free
        "cd work; echo new > new; save new; git gc -q --prune=now" shell
        "work" "rev-parse HEAD" says trim let want:str in
            g "HEAD" git_find fine let id in
                id git_id_text want assert-str=
                g id "new" git_file fine let o:GitObject in o git_data "new\n" assert-str= g git_close o git_data "new\n" assert-str= o git_object_free end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Names, paths, tags
# ---------------------------------------------------------------------------

test "the start of an id, as far as only one has it"
    "git init -q r; cd r; for i in $(seq 1 900); do echo $i; done > n; while read i; do echo blob; echo data ${#i}; echo $i; done < n | git fast-import --quiet; git gc -q --prune=never; for i in $(seq 901 1200); do echo $i | git hash-object -w --stdin; done >/dev/null" shell
    "r" "cat-file --batch-all-objects --batch-check='%(objectname)'" says lines let all:List(str) in
        all strlist_len 1200 assert=
        4096 strbuf_new let sb in
            0 let twice in
                all foreach i in
                    let id:str in
                        i 10 % 0 == if sb id 4 str_take strbuf_append '\n' strbuf_append_char drop end
                        i 50 % 0 == if 36 for k in sb id 5 k + str_take strbuf_append '\n' strbuf_append_char drop end end
                        i 0 > and-if id 4 str_take all i 1 - strlist_get 4 str_take streq end if
                            1 twice+!
                            4 for k in sb id 4 k + str_take strbuf_append '\n' strbuf_append_char drop end
                        end
                    end
                end
                # (so many ids have some that start the same)
                twice 2 > assert-true
            end
            "r" opened let g:Git in
                g "r" sb strbuf_str same-names
                all 0 strlist_get to_upper let id:str in g id git_find fine git_id_text all 0 strlist_get assert-str= g id 20 str_take git_find fine git_id_text all 0 strlist_get assert-str= end
                g "abc" git_find nip as int GIT_NOT_FOUND assert=
                g git_close
            end
        end
    end
end

test "files, entries and tags"
    WORK shell "work" opened let g:Git in
        g "HEAD" git_find fine g "v1-again" git_find fine let head tag in
            g head "dir/deep/file" git_file fine let o:GitObject in o git_data "one\n1\n2\n3\n4\n5\n6\n7\n8\n9\n" assert-str= o git_object_free end
            # (a slash too many is none)
            g head "/dir//deep/" git_entry fine let e:GitEntry in e.kind@ GitKind.tree assert= e.name@ "deep" assert-str= e.mode@ 0o40000 assert= e git_entry_free end
            g head "" git_entry fine let e:GitEntry in e.kind@ GitKind.tree assert= e.name@ "" assert-str= e git_entry_free end
            g head "sub" git_entry fine let e:GitEntry in e.kind@ GitKind.commit assert= e.id@ git_id_text "0123456789012345678901234567890123456789" assert-str= e git_entry_free end
            g head "sub" git_file nip as int GIT_WRONG_KIND assert=
            g head "dir" git_file nip as int GIT_WRONG_KIND assert=
            g head "sub/x" git_file nip as int GIT_NOT_FOUND assert=
            g head "a.txt/x" git_entry nip as int GIT_NOT_FOUND assert=
            g head "dir/nothing" git_entry nip as int GIT_NOT_FOUND assert=
            g head "a.txt" git_last_commits nip as int GIT_WRONG_KIND assert=
            g head "nothing" git_last_commits nip as int GIT_NOT_FOUND assert=
            # a tag's tag, and what it all leads to
            g tag git_tag fine let t:GitTag in
                t.name@ "v1-again" assert-str= t.target_kind@ GitKind.tag assert= t.message@ "a tag of a tag\n" assert-str=
                t.tagger.name@ "Bob B. Bo" assert-str= t.tagger.zone@ -480 assert=
                g t.target@ git_tag fine let u:GitTag in u.name@ "v1" assert-str= u.target_kind@ GitKind.commit assert= u.message@ "version one\nwith more\n" assert-str= u git_tag_free end
                t git_tag_free
            end
            g tag git_commit fine let c:GitCommit in c git_subject "a submodule" assert-str= c git_commit_free end
            g tag "foo/x" git_file fine let o:GitObject in o git_data "1\n" assert-str= o git_object_free end
            g tag "" 2 git_log fine da_len 2 assert=
            g g "a-tree" git_find fine "foo/x" git_file fine git_object_free
            g g "a-tree" git_find fine git_commit nip as int GIT_WRONG_KIND assert=
            g g "big-file" git_find fine git_tree nip as int GIT_WRONG_KIND assert=
            g head git_tag nip as int GIT_WRONG_KIND assert=
            g g "0123456789012345678901234567890123456789" git_find fine git_object nip as int GIT_NOT_FOUND assert=
            g g "0123456789012345678901234567890123456789" git_find fine git_stat ignore nip as int 0 assert=
        end
        g git_close
    end
end

test "an encoding, a signature and a strange name in a commit"
    "git init -q -b main r; cd r; t=$(git mktree </dev/null); printf 'tree %s\\nauthor  <> 12 +0000\\ncommitter A <B> C <d@e> 99999999999999999999999 -0130\\nencoding ISO-8859-2\\ngpgsig -----BEGIN\\n \\n abc\\n parent x\\nmore it\\n\\n\\261\\n\\ntwo' $t > c; git update-ref refs/heads/main $(git hash-object -t commit -w --literally c)" shell
    "r" opened let g:Git in
        g g "main" git_find fine git_commit fine let c:GitCommit in
            c.encoding@ "ISO-8859-2" assert-str= c.message@ "\xb1\n\ntwo" assert-str= c git_subject "\xb1" assert-str=
            c.author.name@ "" assert-str= c.author.email@ "" assert-str= c.author.time@ 12 assert= c.author.zone@ 0 assert=
            c.committer.name@ "A" assert-str= c.committer.email@ "B" assert-str= c.committer.time@ 0 assert= c.committer.zone@ -90 assert=
            c.parent_count@ 0 assert=
            c git_commit_free
        end
        g g "main" git_find fine "" 9 git_log fine da_len 1 assert=
        g g "main" git_find fine "" git_last_commits fine da_len 0 assert=
        g git_close
    end
end

test "modes that git writes no more"
    "git init -q -b main r; cd r; f=$(echo f | git hash-object -w --stdin); printf '100664 blob %s\ta\n100775 blob %s\tb\n100600 blob %s\tc\n' $f $f $f | git mktree > t; git update-ref refs/heads/main $(git commit-tree -m m $(cat t))" shell
    "r" opened let g:Git in
        g g "main" git_find fine git_tree fine let t:GitTree in
            64 strbuf_new let sb in
                t foreach let e:GitEntry in sb e.mode@ put-mode " " strbuf_append e.name@ strbuf_append "\n" strbuf_append drop end end
                sb strbuf_str "r" "ls-tree --format='%(objectmode) %(path)' main" says assert-str=
            end
            t git_tree_free
        end
        g git_close
    end
end

test "a large file: its size without its bytes, and a limit"
    "git init -q -b main r; cd r; head -c 30000000 /dev/zero > big; head -c 2000000 /dev/urandom > random; echo 1 > s; save big; echo more >> big; echo more >> random; save more" shell
    2 for pass in
        "r" opened let g:Git in
            g "HEAD" git_find fine let id in
                g id "big" git_entry fine let e:GitEntry in
                    g e.id@ git_stat fine 30000005 assert= GitKind.blob assert=
                    1000000 g.most!
                    g e.id@ git_object nip as int GIT_TOO_LARGE assert=
                    g e.id@ git_stat fine 30000005 assert= drop
                    GIT_MOST g.most!
                    g e.id@ git_object fine let o:GitObject in o.size@ 30000005 assert= o.data@ 30000000 + 5 "more\n" assert-str= o git_object_free end
                    e git_entry_free
                end
                g id "random" git_file fine let o:GitObject in
                    "r/random" read-scratch o git_data streq assert-true o git_object_free
                end
            end
            g git_close
        end
        "cd r; git gc -q" shell
    end
end

global g_pauses

# The word in g.pause: it ends the walk at the time-th call.
[* | time:int] -> [* | stop:bool]
word pausing g_pauses 1 +! g_pauses @ == end

test "a long walk pauses, and is stopped"
    "git init -q -b main r; cd r; echo 1 > a; save 0; tree=$(git rev-parse 'HEAD^{tree}'); at=$(git rev-parse HEAD); for i in $(seq 200); do at=$(git commit-tree $tree -p $at -m $i); done; git reset -q $at" shell
    "r" opened let g:Git in
        &pausing g.pause!
        g "HEAD" git_find fine let id in
            g id "a" 10 git_log fine let ids in ids da_len 1 assert= ids da_free end
            g_pauses @ 3 assert=
            g id "" git_last_commits fine let ids in ids 0 da_get as GitId git_id_text "" assert-str!= ids da_free end
            g_pauses @ 6 assert=
            8 g.pause_arg!
            g id "a" 10 git_log nip as int GIT_STOPPED assert=
            10 g.pause_arg!
            g id "" git_last_commits nip as int GIT_STOPPED assert=
        end
        g git_close
    end
end

# ---------------------------------------------------------------------------
#  What is refused
# ---------------------------------------------------------------------------

[*, dir:str | err:int] -> [*]
word refused let want in scratch-path git_open nip as int want assert= end end

test "what is no repository, and one of another format"
    "mkdir none; git init -q r; git init -q --bare b.git; : > none/file" shell
    "none" GIT_NO_REPOSITORY refused "none/file" GIT_NO_REPOSITORY refused "missing" GIT_NO_REPOSITORY refused
    "r/.git" opened git_close
    "r" opened git_close
    # (folders above are not searched)
    "mkdir r/in" shell "r/in" GIT_NO_REPOSITORY refused
    "mkdir link; echo 'gitdir: ../r/.git' > link/.git; mkdir bad; echo ../r/.git > bad/.git; mkdir lost; echo 'gitdir: ../gone' > lost/.git" shell
    "link" opened git_close "bad" GIT_DAMAGED refused "lost" GIT_NO_REPOSITORY refused
    "if git init -q --object-format=sha256 s 2>/dev/null; then echo yes; fi" shell
    out "yes\n" streq if "s" GIT_SHA256 refused end
    "if git init -q --ref-format=reftable t 2>/dev/null; then echo yes; fi" shell
    out "yes\n" streq if "t" GIT_UNSUPPORTED refused end
    GIT_SHA256 as Err git_error "SHA-256" assert-contains
    ENOENT neg as Err git_error "No such file or directory" assert-str=
end

test-each "the config says of the format"
    ( "[core]\n\trepositoryformatversion = 0\n" 0 )
    ( "" 0 )
    ( "[core]\nrepositoryformatversion = 1\n[extensions]\npreciousObjects = true\nworktreeConfig\n" 0 )
    ( "[core]\nrepositoryformatversion=1\n[extensions]\nobjectFormat = sha1 ; yes\nrefStorage = \"files\"\n" 0 )
    ( "[CORE] RepositoryFormatVersion = \"1\" # one\n[Extensions]\n\tobjectFormat = sha\\\n256\n" GIT_SHA256 )
    ( "[core]\nrepositoryformatversion = 2\n" GIT_UNSUPPORTED )
    ( "[core]\nrepositoryformatversion = 1\n[extensions]\nrefstorage = reftable\n" GIT_UNSUPPORTED )
    ( "[core]\nrepositoryformatversion = 1\n[extensions]\nsomethingNew = 1\n" GIT_UNSUPPORTED )
    ( "[core]\nrepositoryformatversion = 0\n[extensions]\nsomethingNew = 1\n" 0 )
    ( "[core]\nrepositoryformatversion = 0\n[extensions]\nobjectformat = sha1\n" GIT_UNSUPPORTED )
    ( "[core \"x\"]\nrepositoryformatversion = 7\n[remote \"a ] \\\" b\"]\n\turl = \"a # b\" ; c\n" 0 )
    ( "[core]\nrepositoryformatversion = 0\n[broken\n" GIT_DAMAGED )
    ( "[core]\nx = \"open\n" GIT_DAMAGED )
    ( "[core]\nrepositoryformatversion = many\n" GIT_DAMAGED )
    ( "[core]\n= 1\n" GIT_DAMAGED )
    let config:str want in
        "git init -q --bare r" shell
        "r/config" config write-scratch 2drop
        "r" scratch-path git_open let g:Git err in err as int want assert= err 0 == if g git_close end end
        # (git is of the same mind, but reads those two formats)
        want GIT_SHA256 == or-if config "reftable" contains? end if ret end
        scratch "sh" _sup_command "-c" cmd_arg SETUP "git -C r rev-parse --git-dir" str_cat cmd_arg run
        code 0 == want 0 == assert=
    end
end

test "refs that cannot be read"
    WORK shell
    "work" opened let g:Git in
        "cd work/.git/refs/heads; echo nonsense > odd; : > nothing; echo 'ref: refs/heads/loop2' > loop1; echo 'ref: refs/heads/loop1' > loop2; echo 'ref: ../../../secret' > out" shell
        g "odd" git_find nip as int GIT_DAMAGED assert=
        g "nothing" git_find nip as int GIT_DAMAGED assert=
        g "loop1" git_find nip as int GIT_DAMAGED assert=
        g "out" git_find nip as int GIT_DAMAGED assert=
        g "refs/heads/" git_refs nip as int GIT_DAMAGED assert=
        g "refs/tags/" git_refs fine git_refs_free
        g "main" git_find fine drop
        "cd work/.git/refs/heads; rm odd nothing loop1 loop2 out; i=0; while [ $i -lt 98 ]; do mkdir a; cd a; i=$((i+1)); done; git rev-parse main > end" shell
        g "refs/heads/a/" git_refs fine let refs:GitRefs in refs git_refs_len 1 assert= refs git_refs_free end
        g git_close
    end
end

# ---------------------------------------------------------------------------
#  Histories made at random
# ---------------------------------------------------------------------------

sized_global rng_ 24
[* | int] -> [* | int]
word pick_ rng_ swap rng_below end

[* | n:int] -> [* | path:str]
word some-path match [0] => "a" [1] => "b" [2] => "d/x" [3] => "d/y" [4] => "d/e/z" [5] => "d.c" [6] => "d/e/f/g" [_] => "d-" end end

# What `git fast-import` makes a history of: commits with parents and dates of every kind, whose
# files have few different contents, so that merges often have the same as one of their
# parents.
[*, seed:int | n:int] -> [* | text:str]
word some-history
    65536 strbuf_new let seed n sb in
        rng_ seed xs64_init drop
        1700000000 let when in
            n for i in
                6 pick_ match [0] => 0 when+! [1] => 200 pick_ when-! [_] => 100 pick_ when+! end
                sb "reset refs/heads/main\ncommit refs/heads/main\nmark :" strbuf_append i 1 + strbuf_append_int
                "\ncommitter A <a@b> " strbuf_append when strbuf_append_int " +0000\ndata 1\n" strbuf_append 'a' i 26 % + strbuf_append_char "\n" strbuf_append drop
                i 0 > and-if 25 pick_ 0 > end if
                    sb "from :" strbuf_append i i 5 min pick_ - strbuf_append_int "\n" strbuf_append drop
                    4 pick_ match [0] => 1 [1] => 1 [2] => 7 pick_ 0 == if 2 else 0 end [_] => 0 end for
                        i 1 > if sb "merge :" strbuf_append i i 9 min pick_ - strbuf_append_int "\n" strbuf_append drop end
                    end
                end
                3 pick_ for
                    8 pick_ some-path let path:str in
                        5 pick_ 0 == if sb "D " strbuf_append path strbuf_append "\n" strbuf_append drop
                        else
                            sb "M " strbuf_append 9 pick_ 0 == if "100755" else "100644" end strbuf_append " inline " strbuf_append path strbuf_append "\ndata 1\n" strbuf_append
                            '0' 3 pick_ + strbuf_append_char "\n" strbuf_append drop
                        end
                    end
                end
                sb "\n" strbuf_append drop
                i 12 % 5 == if sb "reset refs/heads/b" strbuf_append i 12 / strbuf_append_int "\nfrom :" strbuf_append i 1 + strbuf_append_int "\n\n" strbuf_append drop end
            end
        end
        sb strbuf_detach
    end
end

test-each "a history made at random is git's"
    ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 ) ( 8 ) ( 9 ) ( 10 ) ( 11 ) ( 12 )
    let seed in
        "history" seed 60 seed 20 * + some-history write-scratch 2drop
        "git init -q --bare r; cd r; git fast-import --quiet --force < ../history" shell
        seed 3 % 1 == if "cd r; git gc -q; git commit-graph write --reachable 2>/dev/null" shell end
        seed 3 % 2 == if "cd r; git repack -qadf; rm -f objects/info/commit-graph" shell end
        "r" opened let g:Git in
            g "r" "main" "a\0b\0d\0d/x\0d/y\0d/e\0d/e/z\0d/e/f\0d/e/f/g\0d.c\0d-\0" same-history
            g "r" "b1" "a\0d\0d/e\0d/x\0" same-history
            g "r" "b0 b3 b2 main b1" "" same-walk
            g "r" "b0 b3 b2" "a" same-walk
            g "r" "b3 b1 main" "d" same-walk
            g "r" "b2 b3 b4 b1" "d/e/z" same-walk
            g git_close
        end
    end
end

# ---------------------------------------------------------------------------
#  Damaged files
# ---------------------------------------------------------------------------

test-each "damaged files give errors, never a wrong read (--check-memory --check-overflow)"
    ( "bytes" "packed.git" 1 750 ) ( "bytes" "packed.git" 2 750 ) ( "bytes" "loose.git" 1 500 ) ( "bytes" "loose.git" 2 500 )
    ( "objects" "loose.git" 1 750 ) ( "objects" "loose.git" 2 750 ) ( "packs" "loose.git" 1 400 ) ( "packs" "loose.git" 2 400 )
    let mode:str repo:str seed rounds in
        SMALL shell
        l2s "tools/l2tests/git_fuzz.sl" root-path cmd_arg "--no-cache" cmd_arg "--check-memory" cmd_arg "--check-overflow" cmd_arg
        "--temp-dir" cmd_arg "tmp" scratch-path cmd_arg "-o" cmd_arg "fuzz" scratch-path cmd_arg run
        code 0 assert=
        "fuzz" scratch-path cmd_new mode cmd_arg repo scratch-path cmd_arg seed int>s cmd_arg rounds int>s cmd_arg run
        err "" assert-str= code 0 assert= out "1\n" assert-str=
    end
end

test-each "without the checks of the compiler too"
    ( "bytes" "77777" ) ( "bytes" "88888" ) ( "objects" "77777" ) ( "objects" "88888" ) ( "packs" "77777" ) ( "packs" "88888" )
    let mode:str seed:str in
        SMALL shell
        l2s "tools/l2tests/git_fuzz.sl" root-path cmd_arg "--no-cache" cmd_arg "-O3" cmd_arg
        "--temp-dir" cmd_arg "tmp" scratch-path cmd_arg "-o" cmd_arg "fuzz" scratch-path cmd_arg run
        code 0 assert=
        "fuzz" scratch-path cmd_new mode cmd_arg "loose.git" scratch-path cmd_arg seed cmd_arg "1000" cmd_arg run
        err "" assert-str= code 0 assert= out "1\n" assert-str=
    end
end

# ---------------------------------------------------------------------------
#  This repository
# ---------------------------------------------------------------------------

test "the history of this repository"
    have-git
    root ".git" path_join exists? not if "no repository here" skip-test end
    root git_open let g:Git err in
        # (one that is cut off, as a server of tests has it, is read too)
        err fine
        root let dir:str in
            dir "log --format=%H HEAD" says-at let want:str in
                g g "HEAD" git_find fine "" 1000000 git_log fine id-lines want assert-str=
                want lines let all:List(str) in
                    # some trees and some files of them
                    120 for i in
                        all all strlist_len i * 120 / strlist_get let hex:str in
                            i 3 % 0 == if
                                dir "ls-tree -r " hex str_cat says-at '\n' count_byte
                                g 0 as GitId g hex git_find fine 1000000 git_diff fine let c:GitChanges in c git_changes_len assert=
                                    c git_changes_len 4 min for k in
                                        c c git_changes_len k 1 + * 5 / git_change_at let x:GitChange in
                                            x.new_mode@ 0o160000 != if g x.new_id@ same-hash end
                                        end
                                    end
                                    c git_changes_free
                                end
                            end
                        end
                    end
                end
            end
            10 for i in
                i match [0] => "README.md" [1] => "CHANGELOG.md" [2] => "stdlib/str.sl" [3] => "stdlib/core/core.sl" [4] => "stdlib" [5] => "selfhost/l2s.sl" [6] => "tools/l2tests" [7] => "LICENSE" [8] => "stdlib/arr.sl" [_] => "docs/reference/stdlib.md" end let path:str in
                    dir "log --format=%H HEAD -- " path str_cat says-at
                    g g "HEAD" git_find fine path 1000000 git_log fine id-lines assert-str=
                end
            end
        end
        g git_close
    end
end

# What git says of the repository at that path; it does not change it.
[*, dir:str | args:str] -> [* | text:str]
word says-at
    let dir:str args:str in
        "GIT_OPTIONAL_LOCKS=0 git -C '" dir str_cat "' " str_cat args str_cat shell out str_copy
    end
end

# The object's bytes have that SHA-1.
[*, g:Git | id:GitId] -> [*]
word same-hash
    let g:Git id in
        g id git_object fine let o:GitObject in
            o.size@ 64 + strbuf_new o.kind@ GitKind.name strbuf_append " " strbuf_append o.size@ strbuf_append_int 0 strbuf_append_char o git_data strbuf_append let sb in
                sb strbuf_str 64 halloc sha1_hex id git_id_text assert-str=
                sb strbuf_free
            end
            o git_object_free
        end
    end
end
