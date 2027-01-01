# git_log - the last commits of a git repository, and the files each one changed
#
#   l2 run examples/git_log.sl                        # of the repository in this directory
#   l2 run examples/git_log.sl ~/src/thing            # of another one
#   l2 run examples/git_log.sl ~/src/thing README.md  # only those that changed this path
#
# git.sl reads the repository's files itself: the git program is not started, and
# nothing is written.

import stdlib.sl
import fmt.sl
import git.sl
import time.sl

const MOST 10                   # commits, and files of each

# A line for the commit, and one for each file it changed.
[*, g:Git | id:GitId] -> [* | err:Err]
word show_commit
    let g:Git id:GitId in
        g id git_commit ?ret let c:GitCommit in
            defer c git_commit_free end
            id git_id_text "%F" c.author.time@ c.author.zone@ 60 * time_format
            let hash:str day:str in
                hash.ptr 8 day c.author.name@ c git_subject "%s %s %s: %s\n" printf
                day str_free hash str_free
            end
            # (the first commit has no parent: everything in it is new)
            g c.parent_count@ if c 0 git_parent else 0 as GitId end id MOST git_diff ?ret
            let changes:GitChanges in
                changes foreach
                    let f:GitChange in f.what@ GitWhat.name f.path@ "    %-8s %s\n" printf end
                end
                changes.more@ if "    ..." puts end
                changes git_changes_free
            end
        end
        0
    end
end

[*, dir:str | path:str] -> [* | err:Err]
word show_log
    let dir:str path:str in
        dir git_open ?ret let g:Git in
            defer g git_close end
            g "HEAD" git_find ?ret let head:GitId in
                g head path MOST git_log ?ret let ids in
                    defer ids da_free end
                    ids foreach let id in g id show_commit ?ret end end
                end
            end
        end
        0
    end
end

word main
    argc 1 > if 1 arg else "." end
    argc 2 > if 2 arg else "" end
    show_log let err in
        err if err git_error "git_log: %s\n" eprintf 1 ret end
    end
    0
end
