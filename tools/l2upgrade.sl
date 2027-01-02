# l2upgrade - `l2 upgrade`: a newer version of an installation, from the git
# repository it came from.  The usage text below has the options.
#
# An installation knows where it came from (SHARE/INSTALL, which
# ./build.sh install writes).  A clone of that repository is kept in
# ~/.cache/l2/upgrade; the new version is built there and installed into a
# directory of its own, tried, copied beside the old one (SHARE-previous.new)
# and then exchanged with it: each file and the directory SHARE change
# places by one rename, so at no moment is one of them missing.  What was
# exchanged is SHARE-previous, and --rollback exchanges it again.
#
# git talks to the repository, and only when `l2 upgrade` is run; nothing
# but git's own requests is sent.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import errno.sl
import termios.sl
import lang/short_circuit.sl
import lang/is.sl

[*] -> [*, addr:ptr | len:int]
word usage
    "usage: l2 upgrade [OPTIONS]

Installs the newest version from the git repository this installation came
from: shows what changes, builds it beside the old one, tries it, and then
exchanges the two.  The version before is kept.

  --check       only show what would change (this asks the repository too)
  --rollback    go back to the version before (and once more: forward again)
  --to REV      this commit, tag or branch, also an older one
  --from URL    another repository; later upgrades come from there too
  --force       also when the installed version is not one of the
                repository's, or is newer
  -y, --yes     do not ask before the build (without a terminal to ask on it
                is needed)

The build takes a few minutes and about 1.5 GB of memory.  The clone in
~/.cache/l2/upgrade stays, for the next time; it can be deleted."
end

global g_share                  # the installation's directory (PREFIX/share/l2)
global g_sharen
global g_prefix
global g_prefixn
global g_url
global g_urln
global g_branch
global g_branchn
global g_commit                 # the installed commit (with -dirty when it had changes)
global g_commitn
global g_files:List(str)        # its files outside of SHARE (paths in PREFIX)
global g_dir                    # ~/.cache/l2/upgrade
global g_dirn

[*, addr:ptr | len:int] -> [*]
word fail "l2 upgrade: " 2swap str_cat eputs 1 exit end

# ---------------------------------------------------------------------------
#  The installation
# ---------------------------------------------------------------------------

# The value of a line `NAME VALUE` of SHARE/INSTALL ("" for none).
[*, record:ptr, record_len:int, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word record-line
    let r rn na nn in
        r rn lines
        let ls in
            ls strlist_len for i in
                ls i strlist_get
                let a n in
                    a n na nn starts_with? n nn > and and-if a nn + u8@ 32 == end if a nn + 1 + n nn - 1 - trim ret end
                end
            end
        end
        ""
    end
end

# The installation this program belongs to; it ends here for a checkout, and
# for one a package manager looks after.
[*] -> [*]
word set-install
    "/proc/self/exe" realpath ignore path_dir path_dir g_sharen! g_share!
    g_share @ g_sharen @
    let s sn in
        s sn "INSTALL" path_join file_read if
            2drop
            s sn "selfhost/l2s.sl" path_join is_file? if
                "this l2 runs from a checkout: git pull and ./build.sh in " s sn str_cat " are its upgrade" str_cat fail
            end
            "this installation does not say where it came from (it is older than l2 upgrade): ./build.sh install once more in a newer checkout" fail ""
        end
        let r rn in
            r rn "by" record-line
            let b bn in
                b bn "deb" streq if "this l2 is a Debian package: install a newer package (apt or dpkg -i), not by l2 upgrade" fail end
                b bn "pacman" streq if "this l2 is a package of pacman's: build the newer package (makepkg -si), not by l2 upgrade" fail end
            end
            r rn "prefix" record-line g_prefixn! g_prefix!
            r rn "url" record-line g_urln! g_url!
            r rn "branch" record-line g_branchn! g_branch!
            r rn "commit" record-line g_commitn! g_commit!
            r rn "files" record-line split_ws g_files!
            r rn "share" record-line s sn streq not if
                "the installation was moved: it was made for " r rn "share" record-line str_cat " and is in " str_cat s sn str_cat fail
            end
        end
    end
end

# Ends here when the installation is somebody else's.
[*] -> [*]
word may-write
    g_share @ g_sharen @ path_dir writable? g_prefix @ g_prefixn @ "bin" path_join writable? and g_prefix @ g_prefixn @ "lib" path_join writable? and
    not if "you may not write in " g_prefix @ g_prefixn @ str_cat ": run it as who installed it (sudo l2 upgrade)" str_cat fail end
end

[*, dir:ptr | dir_len:int] -> [* | bool]
word writable? "\0" str_cat drop 2 syscall.access 0 == end

# ---------------------------------------------------------------------------
#  git
# ---------------------------------------------------------------------------

# The clone.
[*] -> [*, addr:ptr | len:int]
word src g_dir @ g_dirn @ "src" path_join end

# git with the arguments (a strlist), its messages on stderr as they are.
[* | sl:List(str)] -> [*, out:ptr, out_len:int | code:int]
word git
    let sl in
        "git" cmd_new "-c" cmd_arg "core.hooksPath=/dev/null" cmd_arg "-c" cmd_arg "advice.detachedHead=false" cmd_arg
        "GIT_DIR" cmd_unset_env "GIT_WORK_TREE" cmd_unset_env "GIT_INDEX_FILE" cmd_unset_env
        sl strlist_len for i in sl i strlist_get cmd_arg end
        dup cmd_output
        let cmd oa on code in cmd cmd_free sl strlist_free oa on trim code end
    end
end

# git in the clone, the arguments split at spaces.
[*, args:ptr | args_len:int] -> [*, out:ptr, out_len:int | code:int]
word in-src
    split_ws
    let sl in strlist_new "-C" strlist_push src strlist_push sl strlist_extend git end
end

# in-src; a failure ends the run.
[*, args:ptr | args_len:int] -> [*, out:ptr | out_len:int]
word ask-git
    2dup in-src
    let aa an oa on code in code if "git " aa an str_cat " failed" str_cat fail end oa on end
end

[*, rev:ptr | rev_len:int] -> [* | bool]
word has-commit? "rev-parse --verify --quiet " 2swap str_cat "^{commit}" str_cat in-src nip nip 0 == end

# The clone made, or brought up to date.
[*] -> [*]
word fetch
    g_urln @ 0 == if "the installation names no repository: --from URL" fail end
    src path_dir mkdir_p if "cannot make " src path_dir str_cat fail end
    # (a clone of another repository is no use)
    src is_dir? if "config remote.origin.url" in-src drop g_url @ g_urln @ streq not if src rm_tree ignore end end
    "asking " g_url @ g_urln @ str_cat " ..." str_cat puts
    src is_dir? if
        "fetch --quiet --tags --force --prune origin" in-src nip nip
        "remote set-head origin --auto" in-src drop 2drop
    else
        strlist_new "clone" strlist_push "--quiet" strlist_push "--no-checkout" strlist_push g_url @ g_urln @ strlist_push src strlist_push git nip nip
    end
    if "cannot get " g_url @ g_urln @ str_cat fail end
end

# The commit to install: REV's, else the newest of the branch.
[*, to:ptr | to_len:int] -> [*, commit:ptr | commit_len:int]
word target
    let t tn in
        tn if
            "origin/" t tn str_cat 2dup has-commit? if tn! t! else 2drop end
            t tn has-commit? not if "the repository has no " t tn str_cat fail end
        else
            "origin/" g_branch @ g_branchn @ str_cat tn! t!
            g_branchn @ and-if t tn has-commit? end not if
                g_branchn @ if "the repository has no branch " g_branch @ g_branchn @ str_cat " any more: its main one is taken" str_cat puts end
                "" g_branchn! g_branch!
                "origin/HEAD" tn! t!
            end
        end
        "rev-parse " t tn str_cat "^{commit}" str_cat ask-git
    end
end

# ---------------------------------------------------------------------------
#  What changes
# ---------------------------------------------------------------------------

# A commit's subject so long that it is a text is cut.
[*, subject:ptr | len:int] -> [*, addr:ptr | len:int]
word cut
    let a n in
        n 100 <= if a n else a n 97 utf8_truncate "..." str_cat end
    end
end

[*, commit:ptr | commit_len:int] -> [*, addr:ptr | len:int]
word dated "log -1 --date=short --format=%h%x20%x20%ad%x20%x20%s " 2swap str_cat ask-git cut end

# At most max lines of the list, and how many there are more.
[*, sl:List(str), max:int, rest:ptr | rest_len:int] -> [*]
word show-lines
    let sl m r rn in
        sl strlist_len m min for i in "  " write_buf sl i strlist_get r rn "" streq if cut end puts end
        sl strlist_len m > if "  ... and " sl strlist_len m - int>str str_cat " more" str_cat r rn str_cat puts end
    end
end

# The lines CHANGELOG.md has at the new commit and not at the old one; when
# there are none, the commits' subjects.
[*, old:ptr, old_len:int, new:ptr | new_len:int] -> [*]
word show-changes
    let o on n nn in
        "show " n nn str_cat ":CHANGELOG.md" str_cat in-src drop lines
        "show " o on str_cat ":CHANGELOG.md" str_cat in-src drop "\n" 2swap str_cat "\n" str_cat strlist_new
        let ls ta tn fresh in
            ls strlist_len for i in
                ls i strlist_get
                let a l in
                    a l "- " starts_with? if
                        "\n" a l str_cat let line:str in
                            line "\n" str_cat let whole:str in
                                ta tn whole contains? not if fresh a l strlist_push fresh! end
                                whole str_free
                            end
                            line str_free
                        end
                    end
                end
            end
            fresh strlist_len if
                "\nWhat is new (CHANGELOG.md):" puts
                fresh 40 " (CHANGELOG.md in " g_share @ g_sharen @ str_cat " has them then)" str_cat show-lines
            else
                "log --format=%s " o on str_cat ".." str_cat n nn str_cat in-src drop
                let a l in l if "\nThe commits:" puts a l lines 40 "" show-lines end end
            end
        end
    end
    "" puts
end

# ---------------------------------------------------------------------------
#  Trying a version
# ---------------------------------------------------------------------------

# Whether the version in the directory compiles and runs programs: one with
# the library, and one with eval, which has the compiler in it.
[*, share:ptr, share_len:int, scratch:ptr | scratch_len:int] -> [* | bool]
word works?
    let s sn d dn in
        d dn rm_tree ignore d dn mkdir_p ignore
        d dn "p.sl" path_join
        "import stdlib.sl\nimport str.sl\nimport eval.sl\nword main \"6 7 *\" eval drop puti \" l2 works\" puts 0 end\n" file_write ignore
        s sn "l2" path_join cmd_new "run" cmd_arg "p.sl" cmd_arg d dn cmd_cwd
        "XDG_CACHE_HOME" d dn cmd_env
        # (eval's stdlib would be the one in the place it was built for)
        "L2_ROOT" s sn cmd_env "L2_COMPILER" cmd_unset_env 120000 cmd_timeout
        dup cmd_capture
        let cmd oa on ea en code in
            cmd cmd_free
            code 0 == oa on "42 l2 works" contains? and
            dup not if oa on ewrite_buf ea en ewrite_buf end
        end
        d dn rm_tree ignore
    end
end

# ---------------------------------------------------------------------------
#  The exchange
# ---------------------------------------------------------------------------

# (a link that points nowhere is there too)
[*, path:ptr | path_len:int] -> [* | bool]
word there? 2dup is_symlink? if 2drop 1 else exists? end end

# DIR/files/NAME, a new string.
[*, dir:str | name:str] -> [* | path:str]
word in-files "files/" 2swap str_cat let name:str in name path_join name str_free end end

# The two paths change places; one that is not there comes to be there, and
# the other goes.
[*, a:ptr, a_len:int, b:ptr | b_len:int] -> [* | err:Err]
word exchange
    let a an b bn in
        a an there? b bn there?
        let ta tb in
            ta tb or not if 0 ret end
            ta not if a an path_dir mkdir_p ignore b bn a an rename ret end
            tb not if b bn path_dir mkdir_p ignore a an b bn rename ret end
        end
        # (renameat2 with RENAME_EXCHANGE; a file system without it: by a
        # third name)
        a an "\0" str_cat drop b bn "\0" str_cat drop
        let ca cb in -100 ca -100 cb 2 5 316 syscall end
        let r in
            r EINVAL neg != r ENOSYS neg != and if r as Err ret end
        end
        a an ".swap" str_cat
        let t tn in
            a an t tn rename ?ret
            b bn a an rename dup if t tn a an rename ignore ret end drop
            # (both back when the second cannot be had: all is as it was then)
            t tn b bn rename dup if a an b bn rename ignore t tn a an rename ignore end
        end
    end
end

# The installation changes places with the version in the directory OTHER
# (its SHARE is OTHER/share, its other files are in OTHER/files): "" or what
# went wrong, all being as it was then.
[*, other:ptr, other_len:int | files:ptr] -> [*, addr:ptr | len:int]
word swap-with
    let o on fl in
        0 "" 0 as Err
        let done bad badn res in
            fl strlist_len 1 + for i in
                i fl strlist_len < if
                    g_prefix @ g_prefixn @ fl i strlist_get path_join o on fl i strlist_get in-files
                else g_share @ g_sharen @ str_copy o on "share" path_join end
                let a an b bn in
                    a an b bn exchange res!
                    res if 64 strbuf_new "cannot put " strbuf_append a an strbuf_append " in place: " strbuf_append res strerror strbuf_append strbuf_detach badn! bad! end
                    a an str_free b bn str_free
                    res if break end
                    1 done+!
                end
            end
            badn if
                done for i in
                    g_prefix @ g_prefixn @ fl i strlist_get path_join o on fl i strlist_get in-files let to:str from:str in
                        to from exchange ignore to str_free from str_free
                    end
                end
            end
            bad badn
        end
    end
end

# Ctrl-C and the like wait for the end of the exchange.
[* | on:int] -> [*]
word hold
    if SIGINT signal_ignore ignore SIGTERM signal_ignore ignore SIGHUP signal_ignore ignore
    else SIGINT signal_default ignore SIGTERM signal_default ignore SIGHUP signal_default ignore end
end

# The strings of both lists, each once.
[*, a:ptr | b:ptr] -> [* | sl:List(str)]
word union
    let a b in
        strlist_new
        let sl in
            a strlist_len for i in sl a i strlist_get strlist_push sl! end
            b strlist_len for i in b i strlist_get let p pn in a p pn strlist_contains? not if sl p pn strlist_push sl! end end end
            sl
        end
    end
end

# The files under DIR/REL (paths in DIR), but SHARE's.
[*, sl:List(str), dir:ptr, dir_len:int, rel:ptr | rel_len:int] -> [* | sl:List(str)]
word files-under
    let sl d dn r rn in
        d dn r rn path_join listdir ignore
        let dl in
            dl dl_len for i in
                rn if r rn dl i dl_name path_join else dl i dl_name str_copy end
                let p pn in
                    d dn p pn path_join
                    let f fn in
                        g_prefix @ g_prefixn @ p pn path_join let g gn in g gn g_share @ g_sharen @ streq g gn str_free end if
                        elif f fn is_symlink? f fn is_dir? not or if sl p pn strlist_push sl!
                        else sl d dn p pn files-under sl! end
                        f fn str_free
                    end
                end
            end
            dl dl_free
        end
        sl
    end
end

[*] -> [*, addr:ptr | len:int]
word previous g_share @ g_sharen @ "-previous" str_cat end

# ---------------------------------------------------------------------------
#  The commands
# ---------------------------------------------------------------------------

[*, share:ptr | share_len:int] -> [*, addr:ptr | len:int]
word version-of "COMMIT" path_join file_read if 2drop "unknown" else trim end end

[*] -> [*]
word rollback
    previous "share" path_join is_dir? not if "no version before this one is kept" fail end
    may-write
    1 hold
    previous previous "files" path_join strlist_new -rot "" files-under g_files@ swap union swap-with
    let a n in n if a n fail end end
    g_share @ g_sharen @ version-of " is installed again; the one before it is kept (l2 upgrade --rollback goes back)" str_cat puts
end

[* | cmd:ptr] -> [* | code:int]
word run-shown dup cmd_run swap cmd_free end

# The new installation's INSTALL.
[*, commit:ptr, commit_len:int | files:ptr] -> [*, addr:ptr | len:int]
word new-record
    let c cn fl in
        "by build.sh\nprefix " g_prefix @ g_prefixn @ str_cat "\nshare " str_cat g_share @ g_sharen @ str_cat
        "\ncommit " str_cat c cn str_cat "\nurl " str_cat g_url @ g_urln @ str_cat "\nbranch " str_cat g_branch @ g_branchn @ str_cat
        "\nfiles " str_cat fl " " join str_cat "\n" str_cat
    end
end

# Built, installed beside the old one, tried and exchanged with it.
[*, commit:ptr | commit_len:int] -> [*]
word install-commit
    g_dir @ g_dirn @ "stage" path_join previous ".new" str_cat
    let c cn st stn nw nwn in
        "checkout -f -q --detach " c cn str_cat ask-git 2drop
        st stn rm_tree ignore
        "./build.sh" cmd_new "install" cmd_arg "PREFIX=" g_prefix @ g_prefixn @ str_cat cmd_arg
        # (a version from before SHARE= knows the usual place only)
        g_prefix @ g_prefixn @ "share/l2" path_join g_share @ g_sharen @ streq not if "SHARE=" g_share @ g_sharen @ str_cat cmd_arg end
        "DESTDIR=" st stn str_cat cmd_arg src cmd_cwd run-shown if "the new version does not build: the old one stays" fail end
        st stn g_share @ g_sharen @ str_cat
        let sh shn in
            sh shn g_dir @ g_dirn @ "try" path_join works? not if "the new version does not run: the old one stays" fail end
            strlist_new st stn g_prefix @ g_prefixn @ str_cat "" files-under
            let fl in
                sh shn "INSTALL" path_join c cn fl new-record file_write if "cannot write in " st stn str_cat fail end
                # (beside the old one: a rename moves nothing between disks)
                nw nwn rm_tree ignore
                nw nwn "files" path_join mkdir_p if "cannot make " nw nwn str_cat fail end
                "cp" cmd_new "-a" cmd_arg sh shn cmd_arg nw nwn "share" path_join cmd_arg run-shown
                fl strlist_len for i in
                    nw nwn fl i strlist_get in-files st stn g_prefix @ g_prefixn @ str_cat
                    let to:str dir:str in
                        dir fl i strlist_get path_join let from:str in
                            to path_dir mkdir_p ignore
                            "cp" cmd_new "-a" cmd_arg from cmd_arg to cmd_arg run-shown bor
                            from str_free
                        end
                        to str_free dir str_free
                    end
                end
                if nw nwn rm_tree ignore "cannot copy the new version beside the old one: the old one stays" fail end
                sh shn "tools/l2upgrade" path_join is_file? not if "(that version has no l2 upgrade: going back needs ./build.sh install)" puts end
                1 hold
                g_files@ fl union
                let all in
                    nw nwn all swap-with
                    let a n in n if nw nwn rm_tree ignore a n ": the old version stays" str_cat fail end end
                    g_share @ g_sharen @ g_dir @ g_dirn @ "try" path_join works? not if
                        nw nwn all swap-with 2drop nw nwn rm_tree ignore
                        "the new version does not run in its place: the old one is back" fail
                    end
                end
                previous rm_tree ignore
                nw nwn previous rename if "the version before is kept in " nw nwn str_cat ", where l2 upgrade --rollback does not look" str_cat eputs end
                0 hold
            end
        end
        st stn rm_tree ignore
        "" puts
        "l2 " g_share @ g_sharen @ version-of str_cat " is installed; the version before is kept (l2 upgrade --rollback)" str_cat puts
    end
end

# Asks, on a terminal.
[*] -> [* | bool]
word agreed?
    0 isatty not if "there is no terminal to ask on: --yes installs it" fail end
    "Build and install it? [y/N] " write_buf
    16 alloc let b in
        0 b 16 syscall.read 0 > and-if b u8@ 32 bor 121 == end
        b 16 free
    end
end

[*, to:ptr, to_len:int, check:int, force:int | yes:int] -> [*]
word upgrade
    let t tn check force yes in
        check not if may-write end
        fetch
        t tn target
        # (without the -dirty)
        g_commit @ g_commitn @ 2dup 45 index_of_byte dup 0 >= if nip else drop end
        let n nn o on in
            o on has-commit?
            let known in
                known if "installed: " o on dated str_cat else "installed: " g_commit @ g_commitn @ str_cat ", which the repository does not have" str_cat end puts
                on g_commitn @ < if "           (built with changes that are in no commit)" puts end
                n nn o on streq if "it is the newest version" puts tn 0 == force not and if ret end end
                tn if "asked for: " else "newest:    " end n nn dated str_cat puts
                tn 0 == force not and if
                    known not if check if ret end "--force installs it all the same" fail end
                    "merge-base --is-ancestor " o on str_cat " " str_cat n nn str_cat in-src nip nip if
                        "the installed version has commits the repository's newest has not: --force installs that all the same" check if puts ret end fail
                    end
                end
                known if o on n nn show-changes end
            end
            check if ret end
            yes not if agreed? not if "nothing was changed" puts ret end end
            n nn install-commit
        end
    end
end

[* | i:int] -> [*, addr:ptr | len:int]
word value-of 1 + let i in i argc >= if i 1 - arg " needs a value" str_cat fail end i arg end end

word main
    1 0 "" "" 0 0 0
    let i back t tn u un check force yes in
        while i argc < do
            i arg
            let a n in
                a n "--check" streq if 1 check!
                elif a n "--rollback" streq if 1 back!
                elif a n "--force" streq if 1 force!
                elif a n is? ["--yes" | "-y"] if 1 yes!
                elif a n "--to" streq if i value-of tn! t! 1 i+!
                elif a n "--from" streq if i value-of un! u! 1 i+!
                elif a n is? ["--help" | "-h"] if usage puts 0 ret
                else "l2 upgrade: unknown argument " a n str_cat " (l2 upgrade --help)" str_cat eputs 2 ret end
            end
            1 i+!
        end
        set-install
        back if rollback 0 ret end
        "XDG_CACHE_HOME" getenv over 0 > and if "l2/upgrade" path_join else 2drop "HOME" getenv ignore ".cache/l2/upgrade" path_join end g_dirn! g_dir!
        "git" which nip nip not if "git is needed" fail end
        un if
            # (a directory's name, by its whole path)
            u un is_dir? if u un path_abs un! u! end
            u un g_url @ g_urln @ streq not if "" g_branchn! g_branch! end
            un g_urln! u g_url!
        end
        t tn check force yes upgrade
    end
    0
end
