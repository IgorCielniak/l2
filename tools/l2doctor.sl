# l2doctor - `l2 doctor`: whether this installation of L2 is well, and what to
# do where it is not
#
#   l2 doctor             a line for each check, with a command that mends it
#   l2 doctor --json      the same as JSON
#
# It only looks: it ends no process and deletes nothing but the folder it made
# for its own test programs.  A check adds a finding (`found`), which has a state:
# ok, note (something to know: a missing part that not everybody needs, a
# folder to clean) or wrong (it has to be mended).  The exit status is 1 when
# something is wrong.  People paste the output into reports, so the home
# folder is written `~` in it, and of other processes only the name is shown.

flags "--no-ct-run-main"
import stdlib.sl
import argparse.sl
import dyn_arr.sl
import enum.sl
import errno.sl
import fmt.sl
import fs.sl
import json.sl
import net.sl
import process.sl
import pty.sl
import quot.sl
import str.sl
import strbuf.sl
import termios.sl
import time.sl
import ../libs/proc.sl
import ../libs/l2cache.sl
import ../libs/l2leftovers.sl

enum State ok note wrong end

struct Finding
    field section str
    field name str
    field state State
    field text str
    field fix str               # a command, or what to do; "": nothing
end

global g_found                  # the findings (a dyn_arr)
global g_section                # the section of the next ones
global g_section_n
global g_texts                  # texts and lists that go with the section (see kept)
global g_lists
global g_home                   # the home folder, "" when it is not known
global g_home_n
global g_root                   # the tree this program belongs to
global g_root_n
global g_checkout               # 1: the repository, 0: an installation
global g_l2s                    # its compiler
global g_l2s_n
global g_version                # what that says it is
global g_version_n
global g_reader                 # of /proc
global g_uid

# ---------------------------------------------------------------------------
#  Findings
# ---------------------------------------------------------------------------

#section [* | name:str] -> [*]
# The next findings are of this section; what the checks of the last one made is
# given back.
word section
    g_section_n! g_section!
    g_texts @ if g_texts @ da_len for i in g_texts @ i da_get hfree end g_texts @ da_free end
    g_lists @ if g_lists @ da_len for i in g_lists @ i da_get strlist_free end g_lists @ da_free end
    64 da_new g_texts! 16 da_new g_lists!
end

#kept [* | text:str] -> [* | text:str]
# A new text that lives as long as the section, and not longer (one with nothing in
# it may be a literal).
word kept dup if over g_texts @ swap da_push g_texts! end end

#cat [*, a:str | b:str] -> [* | text:str]
word cat str_cat kept end

#split-kept [* | text:str] -> [* | list:ptr]
word split-kept split_ws g_lists @ over da_push g_lists! end

#found [*, name:str, state:State, text:str | fix:str] -> [*]
word found
    let name:str state text:str fix:str in
        Finding.size halloc as Finding let f:Finding in
            g_section @ g_section_n @ f.section!
            name str_copy f.name! state f.state! text str_copy f.text! fix str_copy f.fix!
            g_found @ f da_push g_found!
        end
    end
end

#root [*] -> [* | dir:str]
word root g_root @ g_root_n @ end

#in-root [* | path:str] -> [* | path:str]
word in-root root 2swap path_join end

#home [*] -> [* | dir:str]
word home g_home @ g_home_n @ end

#in-home? [* | path:str] -> [* | flag:flag]
# Whether the path is the home folder, or in it.
word in-home?
    let p:str in
        home nip 1 > if p home starts_with? else 0 end not if 0 ret end
        p.len g_home_n @ == if 1 ret end
        p.ptr g_home_n @ + c@ '/' ==
    end
end

#tilde [* | path:str] -> [* | path:str]
# The path as it is shown.
word tilde
    let p:str in p in-home? if "~" p.ptr g_home_n @ + p.len g_home_n @ - str_cat else p end end
end

#hide-home [* | text:str] -> [* | text:str]
# A text of others, with ~ wherever it has the home folder.
word hide-home home nip 1 > if home "~" replace end end

#plain? [* | word:str] -> [* | flag:flag]
# Whether a shell takes the word as it is.
word plain?
    let w:str in
        w.len for i in
            w.ptr i + c@ let c in c is_alnum? "-_./+," c index_of_byte 0 >= or not if 0 ret end end
        end
        w.len 0 >
    end
end

#sh-word [* | path:str] -> [* | word:str]
# The path as a word of a command, ~ for the home folder (which has to stay out of
# the quotes).
word sh-word
    let p:str in
        p in-home? if
            p.len g_home_n @ - 1 <= if "~" ret end
            p.ptr g_home_n @ 1 + + p.len g_home_n @ 1 + - let rest:str in
                "~/" rest plain? if rest else rest shell_quote end str_cat
            end
        elif p plain? if p else p shell_quote end
    end
end

# ---------------------------------------------------------------------------
#  Files
# ---------------------------------------------------------------------------

#may? [*, path:str | how:int] -> [* | flag:flag]
# access(2): 4 read, 2 write, 1 run.
word may? let p:str how in p "\0" str_cat drop let z in z how syscall.access 0 == z hfree end end end

#strs [*] -> [* | list:ptr]
word strs strlist_new end

# What lies under a folder.
struct Tree
    field files int
    field disk int              # the bytes they take
    field foreign int           # how many are another user's
    field first_foreign str
end

#measure [*, dir:str | t:Tree] -> [*]
word measure
    let dir:str t:Tree in
        dir listdir let dl in
            dl 0 < if ret end
            dl dl_len for i in
                dir dl i dl_name path_join let p:str in
                    p lstat if
                        st-disk t.disk@ + t.disk!
                        st-uid g_uid @ != if t.foreign@ 0 == if p str_copy t.first_foreign! end t.foreign@ 1 + t.foreign! end
                        st-dir? if p t measure else t.files@ 1 + t.files! end
                    end
                    p str_free
                end
            end
            dl dl_free
        end
    end
end

#tree-of [* | path:str] -> [* | t:Tree]
# Of a file or a folder.
word tree-of
    let p:str in
        Tree.size halloc dup Tree.size memzero as Tree let t:Tree in
            "" t.first_foreign!
            p lstat if
                st-disk t.disk! st-uid g_uid @ != if 1 t.foreign! p t.first_foreign! end
                st-dir? if p t measure else 1 t.files! end
            end
            t
        end
    end
end

# ---------------------------------------------------------------------------
#  The installation
# ---------------------------------------------------------------------------

const TOOLS "l2fmt l2cov l2prof l2fuzz l2lsp l2docs lev l2db l2merge l2extract l2rewrite l2learn l2bisect l2reduce l2upgrade l2migrate l2top l2dbview l2mux l2find l2doctor"

#set-root [* | dir:str] -> [*]
# The tree looked at: DIR, or a program's (""): TREE/build/l2doctor of the
# repository, TREE/tools/l2doctor of an installation.
word set-root
    let dir:str in
        dir.len if dir realpath ignore else "/proc/self/exe" realpath ignore path_dir path_dir end str_copy g_root_n! g_root!
    end
    "selfhost/l2s.sl" in-root is_file? g_checkout!
    g_checkout @ if "selfhost/l2s" else "l2s" end in-root g_l2s_n! g_l2s!
end

#rebuild [*] -> [* | fix:str]
# How this tree is made again.
word rebuild
    g_checkout @ if "cd " root sh-word str_cat " && ./build.sh" str_cat ret end
    "by" record let by:str in
        by "build.sh" streq by.len 0 == or if "l2 upgrade --force" else "install the package " by str_cat " made again" str_cat end
    end
end

#record-of [*, tree:str | key:str] -> [* | value:str]
# A line of the tree's INSTALL, "" when there is none.
word record-of
    let tree:str key:str in
        tree "INSTALL" path_join file_read not if 2drop "" ret end
        lines let l in
            l strlist_len for i in
                l i strlist_get let line:str in
                    line key " " cat starts_with? if line.ptr key.len 1 + + line.len key.len 1 + - trim ret end
                end
            end
            ""
        end
    end
end

#record [* | key:str] -> [* | value:str]
word record root 2swap record-of end

#commit-of [* | tree:str] -> [* | commit:str]
# Of an installation; "" for a tree that is none.
word commit-of "COMMIT" path_join file_read if trim else 2drop "" end end

#newer-source? [*, built:str | source:str] -> [* | flag:flag]
word newer-source? file_mtime -rot file_mtime > end

#check-compiler [*] -> [*]
word check-compiler
    "compiler" let name:str in
        g_l2s @ g_l2s_n @ let l2s:str in
            l2s is_file? not if name State.wrong l2s tilde " is missing" str_cat rebuild found ret end
            l2s 1 may? not if name State.wrong l2s tilde " cannot be run" str_cat "chmod +x " l2s sh-word str_cat found ret end
            l2s cmd_new "--version" cmd_arg 10000 cmd_timeout let cmd in
                cmd cmd_capture let out:str err:str code in
                    cmd cmd_free
                    code 0 != out "l2 " starts_with? not or if
                        name State.wrong l2s tilde " does not start" str_cat err first-line let e:str in e.len if ": " str_cat e str_cat end end
                        rebuild found ret
                    end
                    out trim g_version_n! g_version!
                    name State.ok l2s tilde ", " str_cat out trim str_cat "" found
                end
            end
            g_checkout @ if
                l2s "selfhost/l2s.sl" in-root newer-source? if
                    name State.note "older than its source, selfhost/l2s.sl" rebuild found
                end
            end
        end
    end
end

#first-line [* | text:str] -> [* | line:str]
# The first that is an error, else the first; the home folder hidden.
word first-line
    trim let t:str in
        t "error" index_of let i in i 0 > if t.ptr i + t.len i - t! end end
        t '\n' index_of_byte let i in i 0 >= if t.ptr i t! end end
        t hide-home
    end
end

#check-tree [*] -> [*]
# What kind of tree it is, and whether all of it is there.
word check-tree
    g_checkout @ if
        "L2" State.ok root tilde ", the repository" str_cat "" found
    else
        "by" record let by:str in
            "L2" State.ok root tilde by.len if ", installed by " str_cat by str_cat end "" found
        end
        root commit-of "commit" record let c:str in
            c "-dirty" ends_with? if c.ptr c.len 6 - c! end
            let commit:str in
                commit "-dirty" ends_with? if commit.ptr commit.len 6 - commit! end
                commit.len 0 == if
                    "L2" State.wrong "it has no file COMMIT: nothing knows its version" rebuild found
                elif c commit starts_with? not c.len 0 != and if
                    "L2" State.wrong "two versions are mixed: COMMIT says " commit str_cat ", INSTALL says " str_cat c str_cat rebuild found
                end
            end
        end
    end
    strs let missing in
        g_checkout @ if "stdlib/stdlib.sl build/l2 build/libl2s.a build/libl2s.so build/libl2s-live.a"
        else "stdlib/stdlib.sl libs/proc.sl l2 build/libl2s.a build/libl2s.so build/libl2s-live.a" end split_ws let l in
            l strlist_len for i in l i strlist_get in-root is_file? not if missing l i strlist_get strlist_push missing! end end
        end
        g_checkout @ not if
            TOOLS split_ws let l in
                l strlist_len for i in
                    "tools/" l i strlist_get str_cat let t:str in t in-root kept 1 may? not if missing t strlist_push missing! end end
                end
            end
            "files" record "prefix" record let files:str prefix:str in
                files split_ws let l in
                    l strlist_len for i in
                        prefix l i strlist_get path_join exists? not if missing prefix l i strlist_get path_join tilde strlist_push missing! end
                    end
                end
            end
        end
        missing strlist_len if
            "parts" State.wrong "missing: " missing ", " join str_cat rebuild found
        else
            "parts" State.ok g_checkout @ if "the stdlib and the libraries" else "the stdlib, the libraries and the tools" end " are there" str_cat "" found
        end
    end
end

#check-ages [*] -> [*]
# Whether the parts were made together.  (The libraries have no version of their
# own.  An installation writes all its files within a minute.)
word check-ages
    g_l2s @ g_l2s_n @ let l2s:str in
        strs let odd in
            "build/libl2s.a build/libl2s.so build/libl2s-live.a" split_ws let l in
                l strlist_len for i in
                    l i strlist_get in-root let lib:str in
                        lib is_file? l2s is_file? and if
                            g_checkout @ if lib "selfhost/l2s.sl" in-root newer-source?
                            else lib file_mtime l2s file_mtime - abs 3600 > end
                            if odd l i strlist_get path_base strlist_push odd! end
                        end
                    end
                end
            end
            odd strlist_len 0 == if ret end
            g_checkout @ if
                "libraries" State.note odd ", " join " older than their source, selfhost/l2s.sl" str_cat rebuild found
            else
                "libraries" State.wrong odd ", " join " did not come with this l2s: written at another time" str_cat rebuild found
            end
        end
    end
end

#tree-by [* | exe:str] -> [* | tree:str]
# The tree a program of L2 belongs to: where the stdlib is, upwards from it.
word tree-by
    path_dir let d:str in
        4 for
            d "stdlib/stdlib.sl" path_join is_file? if d ret end
            d path_dir d!
        end
        ""
    end
end

#describe-tree [* | tree:str] -> [* | text:str]
word describe-tree
    let t:str in
        t.len 0 == if "a tree that is gone" ret end
        t tilde t commit-of let c:str in c.len if " (" str_cat c str_cat ")" str_cat end end
    end
end

#removal [* | tree:str] -> [* | text:str]
# How an installation is removed.
word removal
    let t:str in
        t "by" record-of let by:str in
            by "build.sh" streq if
                "remove it with ./build.sh uninstall PREFIX=" t "prefix" record-of sh-word str_cat " in the repository" str_cat
            elif by.len if "remove the package l2"
            else "remove it" end
        end
    end
end

#check-path [*] -> [*]
# The l2 and l2s that a shell finds: those of this tree, or of another that hides it.
word check-path
    "PATH" getenv drop ':' split_char "" "" let dirs hiding:str hiding_dir:str in
        "l2 l2s" split_ws let names in
            names strlist_len for k in
                names k strlist_get "" 0 let name:str first:str ours in
                    dirs strlist_len for i in
                        dirs i strlist_get dup 0 == if 2drop "." end let d:str in
                            d name path_join let p:str in
                                p lstat not if continue end
                                p is_file? not if
                                    name " in PATH" cat State.wrong p tilde " leads nowhere" cat "rm " p sh-word cat found continue
                                end
                                p 1 may? not if continue end
                                p realpath ignore tree-by let tree:str in
                                    first.len 0 == if
                                        p first!
                                        tree root streq if
                                            1 ours! name " in PATH" cat State.ok p tilde ", this one" cat "" found
                                        else tree hiding! d hiding_dir! end
                                    elif tree root streq ours not and if
                                        1 ours!
                                        name " in PATH" cat State.wrong
                                        first tilde " is found first, of " cat hiding describe-tree cat ", and hides " cat p tilde cat ", this one" str_cat
                                        tree-age hiding older-tree? if " (the hidden one is newer)" str_cat end
                                        "put " d sh-word cat " before " cat hiding_dir sh-word cat " in PATH, or " cat hiding removal cat found
                                    end
                                end
                            end
                        end
                    end
                    first.len 0 == if
                        name " in PATH" cat
                        g_checkout @ if State.ok "none; in the repository it is ./l2" ""
                        else State.note "none: a shell does not find it" "export PATH=" "prefix" record "bin" path_join sh-word cat ":$PATH" str_cat end
                        found
                    elif ours not if
                        name " in PATH" cat State.note first tilde ", of " cat hiding describe-tree cat ", not this one" cat "" found
                    end
                end
            end
        end
        # (the compiler in C, which is gone)
        "l2c" which if let p:str in
            "l2c in PATH" State.note p tilde ": the compiler of earlier versions, which nothing uses" str_cat "rm " p sh-word str_cat found
        end else 2drop end
    end
end

#tree-age [*] -> [* | seconds:int]
word tree-age g_l2s @ g_l2s_n @ file_mtime end

#older-tree? [*, seconds:int | tree:str] -> [* | flag:flag]
# Whether the compiler of the tree is older.
word older-tree?
    let t:str in
        t "l2s" path_join file_mtime let m in m 0 <= if t "selfhost/l2s" path_join file_mtime m! end m 0 > swap m > and end
    end
end

#check-libraries [*] -> [*]
# The libl2 that C programs link with: another version's may be found before.
word check-libraries
    strs strs let ours others in
        "/usr/local/lib /usr/lib /usr/lib64 /usr/lib/x86_64-linux-gnu" split_ws
        home nip if home ".local/lib" path_join strlist_push end
        "prefix" record let prefix:str in prefix.len if prefix "lib" path_join strlist_push end end
        let l in
            l strlist_len for i in
                "libl2.so libl2.a" split-kept let names in
                    2 for k in
                        l i strlist_get names k strlist_get path_join let p:str in
                            p is_file? not if continue end
                            p realpath ignore let r:str in
                                "build/libl2s.so" in-root realpath ignore kept r streq "build/libl2s.a" in-root realpath ignore kept r streq or
                                if ours p strlist_has? not if ours p strlist_push ours! end
                                elif others r strlist_has? not if others r strlist_push others! end
                            end
                        end
                    end
                end
            end
        end
        others strlist_len if
            "libl2" State.note
            64 strbuf_new others strlist_len for i in i if ", " strbuf_append end others i strlist_get tilde strbuf_append end strbuf_str
            others strlist_len 1 == if " is" else " are" end str_cat " not of this installation: a C program linked with -ll2 may get it" str_cat "" found
        end
    end
end

# ---------------------------------------------------------------------------
#  The environment
# ---------------------------------------------------------------------------

# NAME and what it changes; those after it say how the value is checked.
const VARIABLES "L2_ROOT|the standard library is read from there|tree
L2_COMPILER|the compiler that l2 uses|compiler
L2_BACKEND|which assembler the compiler uses|native nasm
L2_LINKER|which linker the compiler uses|own ld cc
L2_CACHE_DIR|the build cache is there, one for all projects|dir
L2_CACHE_MAX_MB|the size limit of a build cache in MB (0: none)|number
L2_PREFIX_IMAGE|whether builds use images of a program's imports|off check wait
L2_NASM_PARALLEL|how many nasm run at once|number
L2_CHECK_RSTACK|return stack effects are checked in every build|
L2_OPT_DISABLE|optimizations that are left out: programs may be slower|
L2_IR_OFF|a testing switch of -O3: programs may be slower|
L2_IR_SKIP|a testing switch of -O3: programs may be slower|
L2_IR_REGS|a testing switch of -O3: programs may be slower|
L2_IR_JT_MIN|a testing switch of -O3|
L2_IR_NO_REGISTER_CALLS|a testing switch of -O3: programs may be slower|
L2_LOOP_WORDS|a testing switch of -O3|
L2_ASM_PROBE|a testing switch: the compiler only assembles that file|unset
L2_BUILD_MEMORY|the memory in MB that a build script's compilers may take|number
L2_ASYNC_SEED|the order in which async tests run their tasks|
L2_LEARN_DOCS|l2 learn reads the lessons from there|dir
L2_STDLIB|l2 migrate looks for the words of the stdlib there|dir
L2_LOG|what log.sl prints|
L2_REPL_EDITOR|the editor of the REPL|
L2_REPL_STACK|whether the REPL shows the stack|
L2_FORCE_COLOR|whether the REPL has colours|
L2S_LIB|the library linked into programs with eval.sl|file
L2S|the compiler that builds the repository and its tests use|compiler
L2MUX_TMPDIR|l2 mux has its sockets there|dir
LEV_INIT|the file lev reads when it starts|file
LEV_CLIPBOARD|how lev reaches the clipboard|
LEV_TERM|what lev takes the terminal for|
NO_COLOR|messages are without colour|"

# Those that L2's programs and test runs set for each other, in what they start.
const INNER_VARIABLES "L2_COMMAND L2_REPL_RESET L2_REPL_RELOAD L2_REPL_OPEN L2S_WATCH_FD L2MUX L2MUX_PANE L2MUX_SCRIPT L2MUX_FILES L2MUX_ONCE L2_TEST_REBUILT L2TEST_OPTS L2_REQUIRE_TARGET L2_CORPUS_JOBS L2_NASM_CACHE_DIR"

#value-fault [*, value:str | rule:str] -> [* | fault:str]
# What is wrong with a variable's value, "" when it will do.
word value-fault
    let v:str rule:str in
        rule.len 0 == v.len 0 == or if "" ret end
        rule "tree" streq if v "stdlib/stdlib.sl" path_join is_file? if "" else "there is no stdlib/stdlib.sl" end ret end
        rule "dir" streq if
            v exists? not if v path_dir 2 may? if "" else "it is not there and cannot be made" end
            elif v is_dir? not if "it is no folder" elif v 2 may? if "" else "it cannot be written to" end ret
        end
        rule "file" streq if v is_file? if "" else "there is no such file" end ret end
        rule "compiler" streq if v "l2s" streq v which nip nip or if "" else "there is no such program" end ret end
        rule "number" streq if v parse_int nip if "" else "it is no number" end ret end
        rule "unset" streq if "the compiler does nothing else while it is set" ret end
        rule split_ws v strlist_has? if "" else "it can be " rule split_ws ", " join str_cat end
    end
end

#check-variables [*] -> [*]
word check-variables
    0 VARIABLES lines envp let n known at in
        while at @ do
            at @ dup strlen '=' str_cut drop let name:str value:str in
                -1 "" "" let row what:str rule:str in
                    known strlist_len for i in
                        known i strlist_get '|' str_cut drop let k:str rest:str in
                            k name streq if i row! rest '|' str_cut drop rule! what! break end
                        end
                    end
                    row 0 >= if
                        n 1 + n!
                        value rule value-fault let fault:str in
                            name fault.len if State.wrong else State.note end
                            value tilde hide-home ": " cat what str_cat fault.len if "; " cat fault str_cat end
                            fault.len if "unset " name str_cat else "" end found
                        end
                    elif name "L2_" starts_with? INNER_VARIABLES split-kept name strlist_has? not and if
                        n 1 + n!
                        name State.note "nothing in L2 reads it"
                        name known-names did_you_mean kept cat "" found
                    end
                end
            end
            at 8 + at!
        end
        n 0 == if "L2's variables" State.ok "none is set" "" found end
    end
end

#known-names [*] -> [* | names:str]
word known-names
    VARIABLES lines 512 strbuf_new let l sb in
        l strlist_len for i in sb l i strlist_get '|' str_cut drop 2drop strbuf_append " " strbuf_append sb! end
        sb strbuf_str
    end
end

#check-folders [*] -> [*]
# The folders that others name: home, for temporary files, for sockets.
word check-folders
    home nip 0 == if
        "HOME" State.wrong "it is not set: there is no place for the caches and settings" "export HOME=/path/to/your/home" found
    elif home is_dir? not if
        "HOME" State.wrong "that folder is not there" "" found
    end
    temp-dir let t:str in
        t is_dir? not if
            "temporary files" State.wrong t tilde " is not there" str_cat "mkdir -p " t sh-word str_cat found
        elif t 3 may? not if
            "temporary files" State.wrong t tilde " cannot be written to" str_cat "export TMPDIR=/path/to/a/folder/of/yours" found
        else "temporary files" State.ok t tilde "" found end
    end
    "XDG_RUNTIME_DIR" getenv let d:str there in
        there not if
            "XDG_RUNTIME_DIR" State.note "it is not set, so --live, l2 live and lev's :attach are not available" "" found
        elif d is_dir? d 3 may? and not if
            "XDG_RUNTIME_DIR" State.wrong d tilde " is not there or not yours, so --live and l2 live do not work" str_cat "" found
        end
    end
end

#temp-dir [*] -> [* | dir:str]
word temp-dir "TMPDIR" getenv drop dup 0 == if 2drop "/tmp" end end

# ---------------------------------------------------------------------------
#  Programs of others
# ---------------------------------------------------------------------------

# NAME, or several of which one is enough; what they are for; 1 when nothing works without.
const PROGRAMS "/bin/sh|the compiler starts other programs with it, and asks git for its version|1
git|l2 add, l2 deps, l2 update, l2 upgrade, l2 bisect and the marks of changed lines in lev|0
ld|--linker ld, and what the compiler's own linker cannot link|0
cc|C headers with macros (cimport), and --linker cc|0
nasm|--backend nasm, and what the compiler's own assembler cannot do|0
gdb|l2 debug (l2 db does not need it)|0
objdump|the disassembly in l2 db --dap|0
wl-copy xclip xsel|the clipboard in lev, which otherwise asks the terminal for it|0"

#check-programs [*] -> [*]
word check-programs
    PROGRAMS lines let l in
        l strlist_len for i in
            l i strlist_get '|' str_cut drop '|' str_cut drop let names:str what:str needed:str in
                names split-kept "" let each where:str in
                    each strlist_len for k in where.len 0 == if each k strlist_get which if where! else 2drop end end end
                    names " " " or " replace kept let name:str in
                        where.len if name State.ok where tilde ": " cat what cat "" found
                        elif needed "1" streq if name State.wrong "missing: " what cat "install it with the system's package manager" found
                        else name State.note "missing, so not available: " what cat "" found end
                    end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Small programs
# ---------------------------------------------------------------------------

struct Trial
    field name str
    field options str
    field source str
    field pid int
    field out Fd
    field cmd ptr
end

#trial [*, list:ptr, name:str, options:str | source:str] -> [* | list:ptr]
# A program that prints "works", compiled and started in the folder (the current one).
word trial
    let list name:str options:str source:str in
        Trial.size halloc as Trial let t:Trial in
            name t.name! options t.options!
            list da_len "t%d" sprintf let base:str in
                base ".sl" str_cat source file_write ignore
                base ".out" str_cat O_RDWR O_CREAT bor O_TRUNC bor O_CLOEXEC bor 384 open_file t.out!
                g_l2s @ g_l2s_n @ cmd_new base ".sl" str_cat cmd_arg "--run" cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "./" base str_cat cmd_arg
                "--temp-dir" cmd_arg base ".tmp" str_cat cmd_arg
                options split_ws let o in o strlist_len for i in o i strlist_get cmd_arg end end
                "" cmd_stdin cmd_group cmd_tied 20000 cmd_timeout t.cmd!
                t.cmd@ -1 as Fd t.out@ t.out@ cmd_spawn_fds t.pid!
            end
            list t da_push
        end
    end
end

#trial-text [* | t:Trial] -> [* | text:str]
# What it and the compiler said, when it has ended.
word trial-text
    let t:Trial in
        t.pid@ 0 > if t.cmd@ t.pid@ cmd_wait_status let status in
            status -110 == if "it did not end within 20 seconds" ret end
        end end
        t.out@ 0 SEEK_SET seek ignore
        t.out@ fd_read_all ignore t.out@ close ignore
    end
end

global g_trials                 # those that run (a dyn_arr; 0: none), and their folder
global g_trials_dir
global g_trials_dirn

#start-trials [*] -> [*]
# They run while the other checks are made.
word start-trials
    g_l2s @ g_l2s_n @ 1 may? not if ret end
    "l2-doctor-" mkdtemp 0 < if g_trials_dirn! g_trials_dir! ret end
    g_trials_dirn! g_trials_dir!
    getcwd let back:str in
        g_trials_dir @ g_trials_dirn @ chdir ignore
        4 da_new
        "a program" "" "import stdlib.sl\nimport str.sl\nword main \"works\" puts 0 end\n" trial
        "a program with -O3" "-O3" "import stdlib.sl\nimport str.sl\nword main \"works\" puts 0 end\n" trial
        "a program with a C function" "" "import stdlib.sl\nextern long labs(long n)\nword main -7 labs 7 == if \"works\" puts end 0 end\n" trial
        "a program with eval.sl" "" "import stdlib.sl\nimport eval.sl\nword main \"\\\"works\\\" puts\" eval 0 end\n" trial
        g_trials!
        back chdir ignore
    end
end

#check-trials [*] -> [*]
# What came of them.
word check-trials
    g_l2s @ g_l2s_n @ 1 may? not if ret end
    g_trials @ g_trials_dir @ g_trials_dirn @ let l dir:str in
        l 0 == if "a program" State.wrong "no folder can be made for it in " temp-dir tilde str_cat "" found ret end
        l da_len for i in
            l i da_get as Trial let t:Trial in
                t trial-text let text:str in
                    text "\nworks\n" contains? text "works\n" starts_with? or if
                        t.name@ State.ok "compiled, linked and run" "" found
                    else
                        text dir "" replace first-line let why:str in
                            i 2 == if
                                t.name@ State.note "it does not work: " why cat
                                "install the C library's development files (libc6-dev, glibc-devel)" found
                            else
                                t.name@ State.wrong "it does not work: " why.len if why else "it printed nothing" end cat rebuild found
                            end
                        end
                    end
                end
            end
        end
        # (its own folder, made in start-trials)
        dir rm_tree ignore
    end
end

# ---------------------------------------------------------------------------
#  What the kernel allows
# ---------------------------------------------------------------------------

#kernel-check [*, name:str, res:int, what:str | fix:str] -> [*]
# res: what the system call gave, a negative errno when it was refused.
word kernel-check
    let name:str res what:str fix:str in
        res 0 >= if name State.ok "works: " what str_cat "" found
        else
            name State.note res neg ENOSYS == if "this kernel has it not" else "refused (" res neg strerror str_cat ")" str_cat end
            ", so not available: " str_cat what str_cat fix found
        end
    end
end

#proc-number [* | path:str] -> [* | n:int]
# A number in /proc/sys, 0 when it is not there.
word proc-number file_read if trim parse_int drop else 2drop 0 end end

#try-ptrace [*] -> [* | res:int]
# Whether a child may be followed.
word try-ptrace
    fork let pid in
        pid 0 < if pid ret end
        # (PTRACE_TRACEME)
        pid 0 == if 0 0 0 0 syscall.ptrace neg syscall.exit drop end
        pid wait_code neg
    end
end

#try-perf [*] -> [* | res:int]
# A counter of this process's instructions, as l2 bisect has one.
word try-perf
    128 halloc let at in
        at 128 memzero
        at 4 + 128 u32! at 8 + 1 ! at 40 + 32 64 bor !
        at 0 -1 -1 8 syscall.perf_event_open let fd in
            fd 0 >= if fd as Fd close ignore end
            fd
        end
    end
end

#try-uring [*] -> [* | res:int]
word try-uring
    128 halloc let p in
        p 128 memzero
        2 p syscall.io_uring_setup let fd in fd 0 >= if fd as Fd close ignore end fd end
    end
end

#check-kernel [*] -> [*]
word check-kernel
    "ptrace" try-ptrace "l2 db and l2 trace" "in a container: --cap-add=SYS_PTRACE" kernel-check
    "/proc/sys/kernel/yama/ptrace_scope" proc-number let scope in
        g_uid @ 0 != scope 0 > and if
            "ptrace of others" State.note
            "refused (kernel.yama.ptrace_scope is " scope int>str str_cat "), so not available: l2 db --attach, l2 trace --attach" str_cat
            scope 1 == if "start the program under l2 db or l2 trace; for one that runs: sudo l2 db --attach PID.  (sudo sysctl kernel.yama.ptrace_scope=0 lets every program read the others of its user, until the next boot: it weakens the whole machine)"
            elif scope 2 == if "sudo l2 db FILE, for that one command"
            else "it stays so until the next boot" end found
        end
    end
    "perf counters" try-perf "l2 bisect --time and --bench count instructions; without, they only measure times"
    "/proc/sys/kernel/perf_event_paranoid" proc-number 2 > if "nothing has to be done: times are measured.  (sudo sysctl kernel.perf_event_paranoid=2, until the next boot, lets the programs of all users count: it weakens the whole machine)" else "" end kernel-check
    "io_uring" try-uring "async_uring.sl and uring.sl; async_uring.sl works without it, by epoll"
    "/proc/sys/kernel/io_uring_disabled" proc-number if "nothing has to be done for async_uring.sl.  (sudo sysctl kernel.io_uring_disabled=0, until the next boot, opens it to all programs: it weakens the whole machine)" else "" end kernel-check
    # (the filter's address 0: EFAULT where there are filters, and nothing is changed)
    "system call filters" 22 2 0 0 0 syscall.prctl let r in r EFAULT neg == if 0 else r end end
    "l2 find EXAMPLE, l2 fuzz and l2 extract, which run words where they can do no harm (seccomp BPF)" "" kernel-check
    "pseudo-terminals" pty_open let m s in m as int 0 >= if s close ignore m close ignore end m as int end "l2 mux and lev's :term" "" kernel-check
end

# ---------------------------------------------------------------------------
#  The caches
# ---------------------------------------------------------------------------

#fnv2 [*, addr:ptr, n:int, h:int | h2] -> [*, h' | h2']
# As the compiler names a file of the build cache by what is in it (its bc-fnv2).
:asm fnv2 [*, addr:ptr:rsi, n:int:rcx, h:r8 | h2:r9] -> [*, h':r8 | h2':r9] {
    mov rdx, 1099511628211
    test rcx, rcx
    jle .done
.loop:
    movzx eax, byte [rsi]
    xor r8, rax
    imul r8, rdx
    xor r9, rax
    imul r9, rdx
    inc rsi
    dec rcx
    jnz .loop
.done:
    mov rax, 0x7fffffffffffffff
    and r8, rax
    and r9, rax
}
;

#content-name [* | text:str] -> [* | name:str]
word content-name
    let t:str in
        t 0x4bf29ce484222325 0x1234567890abcdef t.len + fnv2 let h h2 in
            48 strbuf_new h strbuf_append_hex "x" strbuf_append h2 strbuf_append_hex strbuf_str
        end
    end
end

#cache-fault [*, path:str, name:str | left:int] -> [*, left:int | fault:int]
# A file of a build cache: 0 good, 1 damaged, 2 none of its files.  An assembly is
# named by its hash; it is read while left, the bytes that may still be read, lasts.
word cache-fault
    let p:str name:str left in
        name ".asm" ends_with? if
            st-size left > if left 0 ret end
            left st-size - left!
            p file_read if content-name name.ptr name.len 4 - streq not else 2drop 1 end left swap ret
        end
        name ".manifest" ends_with? if
            p file_read if "l2s-build-cache " starts_with? not else 2drop 1 end left swap ret
        end
        left name ".image" ends_with? name ".tmp" contains? or name ".new" ends_with? or name ".lock" ends_with? or if 0 else 2 end
    end
end

global g_left                   # how many bytes of the caches may still be read

#check-build-cache [*, name:str | dir:str] -> [*]
# A build cache of l2s: its size and limit, and its files.
word check-build-cache
    let name:str dir:str in
        dir is_dir? not if ret end
        0 0 strs strs dir listdir let size files damaged foreign dl in
            dl 0 < if name State.wrong dir tilde " cannot be read" str_cat "chmod u+rwx " dir sh-word str_cat found ret end
            dl dl_len for i in
                dir dl i dl_name path_join let p:str in
                    p lstat if
                        size st-size + size! files 1 + files!
                        p dl i dl_name g_left @ cache-fault let fault in
                            g_left!
                            # (not one that a build is writing now)
                            fault 1 == st-mtime realtime drop 60 - < and if damaged p strlist_push damaged! end
                            fault 2 == if foreign p strlist_push foreign! end
                        end
                    end
                end
            end
            "L2_CACHE_MAX_MB" getenv drop dup if parse_int not if drop 512 end else 2drop 512 end let limit in
                name State.ok dir tilde ", " str_cat files "file" "files" counted str_cat ", " str_cat size bytes str_cat
                limit if " (the limit is " str_cat limit int>str str_cat " MB)" str_cat else " (no limit)" str_cat end "" found
            end
            damaged strlist_len if
                name State.wrong damaged strlist_len "file is" "files are" counted " damaged" str_cat damaged rm-command found
            end
            foreign strlist_len if
                name State.note foreign strlist_len "file is" "files are" counted " not of the cache" str_cat foreign rm-command found
            end
            dir may-write-check
        end
    end
end

#may-write-check [* | dir:str] -> [*]
# A folder the tools have to write to.
word may-write-check
    let d:str in
        d lstat st-uid g_uid @ != and if
            d tilde State.wrong "it is another user's" "sudo chown -R \"$USER\" " d sh-word str_cat found
        elif d 3 may? not if
            d tilde State.wrong "it cannot be written to" "chmod u+rwx " d sh-word str_cat found
        end
    end
end

#rm-command [* | paths:ptr] -> [* | command:str]
word rm-command
    let l in
        128 strbuf_new "rm -r" strbuf_append
        l strlist_len for i in " " strbuf_append l i strlist_get sh-word strbuf_append end
        strbuf_str
    end
end

# What the tools keep; 1: under the limit that is for all of them.
const CACHES "l2/run|1|the programs of l2 run
l2/find|1|the programs of l2 find
l2/mux|1|the scripts of l2 mux
l2s|1|build scripts and what compile-time C functions need
l2/bisect|0|the versions that l2 bisect built
l2/upgrade|0|the source that l2 upgrade builds from
l2/try-packages|0|what tools/try_packages.sh works in"

#check-caches [*] -> [*]
word check-caches
    40000000 g_left!
    cache_home let base:str in
        base.len 0 == if "caches" State.note "no home folder, so nothing is kept between two runs" "" found ret end
        0 let some in
            CACHES lines let l in
                l strlist_len for i in
                    l i strlist_get '|' str_cut drop '|' str_cut drop let sub:str limited:str what:str in
                        base sub path_join let d:str in
                            d is_dir? not if continue end
                            1 some!
                            d tree-of let t:Tree in
                                limited "0" streq t.disk@ 500000000 > and if
                                    sub State.note d tilde ", " cat t.disk@ bytes cat ": " cat what cat "; made again when it is needed" cat
                                    d one-rm kept found
                                else sub State.ok d tilde ", " cat t.disk@ bytes cat ": " cat what cat "" found end
                                t.foreign@ if
                                    sub State.wrong t.first_foreign@ tilde
                                    t.foreign@ 1 > if t.foreign@ 1 - " and %d more" sprintf kept str_cat end
                                    t.foreign@ 1 == if " is" else " are" end cat " another user's (sudo l2?)" cat
                                    "sudo chown -R \"$USER\" " d sh-word cat found
                                end
                            end
                            d may-write-check
                        end
                    end
                end
            end
            some if check-limit else "caches" State.ok "nothing is kept yet in " base tilde str_cat "" found end
        end
        base "l2" path_join check-old-files
    end
    "L2_CACHE_DIR" getenv drop dup if "L2_CACHE_DIR" 2swap "l2s" path_join check-build-cache else 2drop end
    getcwd "build/.l2cache/l2s" path_join "the build cache here" 2swap check-build-cache
end

#check-limit [*] -> [*]
# The one limit of run, find and l2s together.
word check-limit
    cache_entries cache_limit let l limit in
        l cache_total let total in
            "limit" State.ok
            total bytes " in " str_cat l da_len "entry" "entries" counted str_cat
            limit 0 == if ", without a limit (L2_CACHE_MAX_MB is 0)" str_cat
            else
                " of at most " str_cat limit 1048576 / int>str str_cat " MB (L2_CACHE_MAX_MB)" str_cat
                total limit > if "; l2 run and l2 find make room, once an hour" str_cat end
            end
            "" found
        end
        l cache_free
    end
end

#one-rm [* | path:str] -> [* | command:str]
word one-rm sh-word "rm -r " 2swap str_cat end

#check-old-files [* | dir:str] -> [*]
# Files in ~/.cache/l2 that no version of L2 made: nothing of L2 removes them.
word check-old-files
    let dir:str in
        dir listdir strs 0 let dl old size in
            dl 0 < if ret end
            dl dl_len for i in
                dl i dl_name let n:str in
                    # (cleaned: when the limit was looked at last)
                    "run find bisect upgrade try-packages cleaned" split-kept n strlist_has? n cache_old_name? or not if
                        dir n path_join let p:str in
                            old p strlist_push old!
                            p tree-of Tree.disk@ size + size!
                        end
                    end
                end
            end
            old strlist_len if
                "l2" State.note old strlist_len "file" "files" counted " that L2 did not make, " str_cat size bytes str_cat
                old rm-command found
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  What was left behind
# ---------------------------------------------------------------------------

#check-leftovers [*] -> [*]
word check-leftovers
    leftovers realtime drop let l now_ in
        l da_len for i in
            l i da_get as Leftover let k:Leftover in
                k.name@ State.note
                k.paths@ strlist_len k.sockets@ if "socket" "sockets" else "piece" "pieces" end counted kept " " cat k.what@ str_cat
                k.sockets@ not if ", " cat k.disk@ bytes cat ", up to " cat now_ k.oldest@ - days cat " old" str_cat end
                "l2 clean --leftovers" found
            end
        end
        l da_len 0 == if "temporary files" State.ok "nothing was left behind" "" found end
    end
    0 let servers in
        mux_dir let d:str in
            d listdir let dl in
                dl 0 < if ret end
                dl dl_len for i in
                    d dl i dl_name path_join let p:str in
                        p lstat if st-socket? else 0 end if
                            p unix_connect let fd in fd 0 >= if servers 1 + servers! fd as Fd close ignore end end
                        end
                    end
                end
            end
        end
        servers if "l2 mux" State.ok servers "server runs" "servers run" counted "" found end
    end
end

#check-processes [*] -> [*]
# Tools of L2 that go on though what started them is gone.  (l2 mux's servers do so
# on purpose: one is left over only when nobody can reach it, its socket being gone.)
word check-processes
    0 256 da_new let n pids in
        g_reader @ pids proc_pids pids!
        TOOLS " l2 l2s find" str_cat split_ws let names in
            pids da_len for i in
                pids i da_get let pid in
                    pid getpid == if continue end
                    pid "/proc/%d/status" sprintf kept let p:str in
                        g_reader @ p proc_text not if 2drop continue end
                        let s:str in
                            s "Name" proc_status str_copy kept s "PPid" proc_status parse_int drop s "Uid" proc_status parse_int drop s "State" proc_status str_copy kept
                            let name:str parent uid state:str in
                                # (the id is the first number of the line)
                                names name strlist_has? not if continue end
                                state "Z" starts_with? if continue end
                                parent reaper? not if continue end
                                pid "/proc/%d" sprintf lstat st-uid g_uid @ == and not if continue end
                                name "find" streq if pid find-program? not if continue end end
                                name "l2mux" streq if
                                    pid mux-reachable? if continue end
                                end
                                n 1 + n!
                                name State.note pid "process %d goes on, but what started it has ended" sprintf kept
                                pid "kill %d" sprintf kept found
                            end
                        end
                    end
                end
            end
        end
        n 0 == if "processes" State.ok "none was left behind" "" found end
    end
end

#reaper? [* | pid:int] -> [* | flag:flag]
# Whether a process only takes over those whose parent has ended.  (In a container
# process 1 may be a shell, which started them.)
word reaper?
    "/proc/%d/comm" sprintf let p:str in
        "systemd init tini dumb-init docker-init catatonit" split_ws g_reader @ p proc_text drop trim strlist_has?
    end
end

#find-program? [* | pid:int] -> [* | flag:flag]
# The program that l2 find built, not find(1).
word find-program?
    "/proc/%d/exe" sprintf let p:str in g_reader @ p proc_link if "/l2/find/" contains? else 2drop 0 end end
end

#mux-reachable? [* | pid:int] -> [* | flag:flag]
# Whether a server's socket is still where its clients look: its number is in
# /proc/net/unix with the path.
word mux-reachable?
    let pid in
        "/proc/net/unix" file_read not if 2drop 1 ret end
        lines let l in
            pid "/proc/%d/fd/3" sprintf let p:str in
                g_reader @ p proc_link not if 2drop 1 ret end
                "socket:[" "" replace "]" "" replace let inode:str in
                    l strlist_len for i in
                        l i strlist_get split-kept let w in
                            w strlist_len 8 >= if
                                w 6 strlist_get inode streq if w 7 strlist_get lstat st-socket? and ret end
                            end
                        end
                    end
                end
            end
        end
        1
    end
end

# ---------------------------------------------------------------------------
#  The output
# ---------------------------------------------------------------------------

#count-of [* | state:State] -> [* | n:int]
word count-of
    0 let state n in
        g_found @ da_foreach as Finding let f:Finding in f.state@ state == if n 1 + n! end end end
        n
    end
end

#shortened [* | fix:str] -> [* | fix:str]
# A command that removes many things: the first ten.
word shortened
    let fix:str in
        fix "rm -r " starts_with? not if fix ret end
        fix ' ' split_char let w in
            w strlist_len 12 - let more in
                more 1 < if fix ret end
                128 strbuf_new 12 for i in i if " " strbuf_append end w i strlist_get strbuf_append end
                more "   # and %d more, all in l2 doctor --json" sprintf strbuf_append strbuf_str
            end
        end
    end
end

#print-text [*] -> [*]
word print-text
    1 as Fd isatty "NO_COLOR" getenv nip nip not and "" let colour last:str in
        "l2 doctor: " g_version_n @ if g_version @ g_version_n @ else "L2" end str_cat puts
        g_found @ da_foreach as Finding let f:Finding in
            f.section@ last streq not if f.section@ last! "" puts last puts end
            "  " write_buf
            f.state@ match
                [State.ok] => colour if "\e[32mok   \e[0m " else "ok    " end
                [State.note] => colour if "\e[33mnote \e[0m " else "note  " end
                [State.wrong] => colour if "\e[1;31mWRONG\e[0m " else "WRONG " end
            end
            write_buf
            f.name@ 18 32 pad_right write_buf "  " write_buf f.text@ puts
            f.fix@ let fix:str in fix.len if "          -> " write_buf fix shortened puts end end
        end end
        "" puts
        State.wrong count-of State.note count-of let w n in
            w if w "thing is" "things are" counted " wrong" str_cat else "nothing is wrong" end
            n if ", " str_cat n "note" "notes" counted str_cat end puts
        end
    end
end

#print-json [*] -> [*]
word print-json
    json_new_object let o in
        o "l2" g_version @ g_version_n @ json_new_str json_set
        "root" root tilde json_new_str json_set
        "kind" g_checkout @ if "repository" else "installation" end json_new_str json_set
        "wrong" State.wrong count-of json_new_int json_set
        "notes" State.note count-of json_new_int json_set
        json_new_array let a in
            g_found @ da_foreach as Finding let f:Finding in
                a json_new_object
                "section" f.section@ json_new_str json_set
                "name" f.name@ json_new_str json_set
                "state" f.state@ match [State.ok] => "ok" [State.note] => "note" [State.wrong] => "wrong" end json_new_str json_set
                "text" f.text@ json_new_str json_set
                f.fix@ let fix:str in fix.len if "fix" fix json_new_str json_set end end
                json_push drop
            end end
            "checks" a json_set drop
        end
        1024 strbuf_new o 2 json_emit_pretty strbuf_str puts
    end
end

#look [* | dir:str] -> [*]
# All checks of the tree DIR, "": this program's.
word look
    64 da_new g_found!
    "" proc_new g_reader!
    syscall.geteuid g_uid!
    "HOME" getenv drop let h:str in
        while h.len 1 > if h.ptr h.len + 1 - c@ '/' == else 0 end do h.ptr h.len 1 - h! end
        h g_home_n! g_home!
    end
    set-root
    "stdlib/stdlib.sl" in-root is_file? not if
        "l2 doctor: " root str_cat " is no installation of L2: it has no stdlib/stdlib.sl" str_cat eputs 2 exit
    end
    start-trials
    "Installation" section check-tree check-compiler check-ages check-path check-libraries
    "Environment" section check-folders check-variables
    "Programs of the system" section check-programs
    "Small programs" section check-trials
    "Kernel" section check-kernel
    "Caches" section check-caches
    "Left behind" section check-leftovers check-processes
end

word main
    "l2 doctor" "Checks this installation of L2 and says what is wrong and how to mend it.\nIt only looks: nothing is ended or deleted.  Exit status: 1 when something is\nwrong, else 0." ap_new
    "json" 'j' "as JSON" ap_flag
    "root" 'r' "look at the installation in this folder (PREFIX/share/l2, or a checkout)" ap_option
    let ap in
        defer ap ap_free end
        ap ap_parse match
            [AP_HELP] => 0
            [AP_ERROR] => 2
            [_] =>
                ap "root" "" ap_get_or look
                ap "json" ap_count if print-json else print-text end
                State.wrong count-of 0 !=
        end
    end
end
