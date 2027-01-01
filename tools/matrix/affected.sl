# tools/matrix/affected - which tests a change can make fail
#
#   root affected_read                 # once: who uses whom among the repository's files
#   changed affected_from              # a List of paths: what changed
#   affected_all?                      # the compiler, or something all tests go through
#   "tests/basic/x.sl" affected?       # does this file use a changed one, at any remove
#
# A file uses what it imports, embeds, or, for the suites of tools/l2tests and the compiler,
# names anywhere but in a comment; a suite also the tools it starts (`l2 fmt`, build/l2fmt)
# and what is in a folder it names.  A test uses the files beside it that are called like it
# (x.expected, x.meta.json).  What has no known use counts as used by all.
#
# It reads the text of the files and does not run them, so it can miss a way that one file
# is used by another: what is left out for its sake has to be run now and then all the same.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import process.sl
import smap.sl
import lang/short_circuit.sl
import lang/is.sl

global __af_root
global __af_root_n
global __af_files:List(str)     # the paths, below the root
global __af_index:Map(str int)  # path -> number
global __af_named               # a smap: last part of a path -> a dyn_arr of numbers
global __af_users               # a dyn_arr: for each file a dyn_arr of those that use it
global __af_embeds              # ... that have it in them as text: what it uses is not theirs
global __af_folders:List(str)   # each "SUITE FOLDER/"
global __af_hit:List(int)       # 1 for each file that is affected
global __af_all

[* | i:int] -> [* | path:str]
word __af_path __af_files@ swap strlist_get end

# The file's number, or -1.
[* | path:str] -> [* | i:int]
word __af_find __af_index@ -rot smap_find not if drop -1 end end

[*, dir:str | name:str] -> [* | i:int]
word __af_find_in
    path_join let p:str in
        p path_normalize let q:str in q __af_find q str_free end p str_free
    end
end

# `user` uses `file` (numbers).
[*, table:ptr, user:int | file:int] -> [*]
word __af_uses
    let table user file in
        user file == file 0 < or if ret end
        table file da_get user da_push let l in table file l da_set_at end
    end
end

# An import of the file at `from`, as the compiler looks for it.
[*, from:str | name:str] -> [* | i:int]
word __af_import
    let from:str name:str in
        from path_dir name __af_find_in dup 0 >= if ret end drop
        "stdlib . tools compiler" split_ws let dirs in
            dirs strlist_len for k in
                dirs k strlist_get name __af_find_in dup 0 >= if ret end drop
            end
        end
        -1
    end
end

[* | c:int] -> [* | bool]
word __af_name_char? dup is_alnum? swap is? ['_' | '-' | '.' | '/'] or end

# Whether a file's names in its text count, not only its imports.
[* | path:str] -> [* | bool]
word __af_names?
    let p:str in
        p "tools/l2tests/" starts_with? or-if p ".meta.json" ends_with? end
        or-if p "selfhost/" starts_with? and-if p "_ssa_c.sl" ends_with? not end end
    end
end

[* | path:str] -> [* | bool]
word affected_suite?
    let p:str in p "tools/l2tests/test_" starts_with? and-if p ".sl" ends_with? end end
end

# A word of such a text: a file by its path or its last part, a tool, a folder.
[*, user:int, before:str | word:str] -> [*]
word __af_word
    let user before:str name:str in
        # (all of the standard library, for the search of the console)
        name "find_all.sl" ends_with? if ret end
        name path_ext nip 1 > if
            # (a path of the repository is that file alone: many are called main.sl)
            name '/' index_of_byte 0 > if
                name __af_find let at in at 0 >= if __af_users @ user at __af_uses ret end end
            end
            __af_named @ name path_base smap_find if
                let l in l da_len for i in __af_users @ user l i da_get __af_uses end end
            else drop end
            ret
        end
        user __af_path affected_suite? not if ret end
        name "build/" starts_with? or-if before "l2" streq end if
            name path_base let tool:str in
                __af_users @ user "tools/" tool str_cat ".sl" str_cat __af_find __af_uses
                __af_users @ user "tools/" tool "l2" strip_prefix drop str_cat "/main.sl" str_cat __af_find __af_uses
                __af_users @ user "tools/l2" tool str_cat ".sl" str_cat __af_find __af_uses
            end
        end
        while name "/" ends_with? do -1 name.len+! end
        name is? ["tests" | "examples" | "extra_tests" | "stdlib" | "docs" | "tools" | "selfhost"]
        or-if name '/' index_of_byte 0 > and-if __af_root @ __af_root_n @ name path_join is_dir? end end if
            __af_folders@ user __af_path " " str_cat name str_cat "/" str_cat strlist_push __af_folders!
        end
    end
end

# Without the " around it.
[* | s:str] -> [* | s:str]
word __af_unquoted
    let s:str in
        s.len 2 >= and-if s.ptr u8@ '"' == end and-if s.ptr s.len + 1 - u8@ '"' == end if s.ptr 1 + s.len 2 - else s end
    end
end

# One line of a file.
[*, user:int, names:bool | line:str] -> [*]
word __af_line
    trim let user names line:str in
        line.len 0 == or-if line "#" starts_with? end if ret end
        line split_ws let words in
            words strlist_len 1 > if
                words 0 strlist_get is? ["import" | "cimport"] if
                    __af_users @ user user __af_path words 1 strlist_get __af_unquoted __af_import __af_uses
                end
                words 0 strlist_get "embed" streq words strlist_len 2 > and if
                    __af_embeds @ user user __af_path words 2 strlist_get __af_unquoted __af_import __af_uses
                end
            end
            words strlist_free
        end
        names not if ret end
        0 "" let i before:str in
            while i line.len < do
                i let from in
                    while i line.len < and-if line.ptr i + u8@ __af_name_char? end do 1 i+! end
                    i from > if
                        line.ptr from + i from - let one:str in user before one __af_word one before! end
                    else 1 i+! end
                end
            end
        end
    end
end

# git's output for these arguments, as lines; the run ends without git.
[* | args:List(str)] -> [* | lines:List(str)]
word __af_git
    "git" cmd_new let args c in
        args strlist_len for i in c args i strlist_get cmd_arg drop end
        c __af_root @ __af_root_n @ cmd_cwd drop
        c cmd_capture let out:str err:str code in
            code if "affected: git: " err str_cat eputs 2 exit end
            err str_free c cmd_free
            # (the lines are parts of the output: it stays)
            out lines
        end
    end
end

# Reads which file uses which, in the repository at `root`.
[* | root:str] -> [*]
word affected_read
    realpath if "affected: no such folder" eputs 2 exit end __af_root_n! __af_root!
    "ls-files --cached --others --exclude-standard -- *.sl *.md *.json *.h *.c *.js *.css *.sh" split_ws __af_git __af_files!
    strlist_new __af_folders!  0 __af_all!
    4096 smap_new __af_index!  4096 smap_new __af_named!
    __af_files@ strlist_len let n in
        n da_new __af_users!  n da_new __af_embeds!  n da_new __af_hit!
        n for i in
            __af_index@ i __af_path i smap_set drop
            __af_users @ 2 da_new da_push __af_users!  __af_embeds @ 2 da_new da_push __af_embeds!
            __af_hit@ 0 da_push __af_hit!
            i __af_path path_base let base:str in
                __af_named @ base smap_find not if drop 2 da_new end i da_push let l in __af_named @ base l smap_set drop end
            end
        end
        n for i in
            i __af_path let path:str in
                path ".sl" ends_with? or-if path ".md" ends_with? end or-if path ".meta.json" ends_with? end if
                    __af_root @ __af_root_n @ path path_join let p:str in p file_read p str_free end 0 == if
                        let text:str in
                            path __af_names? let names in
                                text.ptr text.len let rest:str in
                                    while rest.len do rest '\n' cut_char rest! let line:str in i names line __af_line end end
                                end
                            end
                            text str_free
                        end
                    else 2drop end
                end
            end
        end
    end
end

# It is affected, and so is what uses it.
[* | i:int] -> [*]
word __af_mark
    let i in
        i 0 < if ret end
        __af_hit@ i da_get if ret end
        __af_hit@ i 1 da_set_at
        __af_users @ i da_get let l in l da_len for k in l k da_get __af_mark end end
    end
end

# What all tests go through: how they are built and run.
[* | path:str] -> [* | bool]
word __af_everything?
    let p:str in
        p "selfhost/" starts_with? or-if p "compiler/" starts_with? end or-if p "build." starts_with? end or-if p "tools/build" starts_with? end
        or-if p is? ["tools/l2tests/run.sh" | "tools/l2tests/nasm_cache.sl"] end
    end
end

# A changed file: what it touches at once.
[* | path:str] -> [*]
word __af_changed
    let p:str in
        p __af_everything? if 1 __af_all! ret end
        __af_folders@ strlist_len for k in
            __af_folders@ k strlist_get ' ' cut_char let suite:str folder:str in
                p folder starts_with? if suite __af_find __af_mark end
            end
        end
        # (recordings of a suite)
        p "tools/l2tests/data/goldens/" starts_with? if "tools/l2tests/" p path_stem str_cat ".sl" str_cat __af_find __af_mark ret end
        p __af_find let i in
            i 0 >= if
                i __af_mark
                __af_embeds @ i da_get let l in l da_len for k in l k da_get __af_mark end end
            end
            p ".sl" ends_with? if
                # (one that is gone: who used it cannot be told)
                i 0 < and-if p "stdlib/" starts_with? end if 1 __af_all! end
                ret
            end
            p is? ["CHANGELOG.md" | ".gitignore" | "LICENSE"] or-if p ".md" ends_with? end or-if p ".github/" starts_with? end if ret end
            p "tests/" starts_with? or-if p "examples/" starts_with? end or-if p "extra_tests/" starts_with? end if
                p __af_beside ret
            end
            i 0 < or-if __af_users @ i da_get da_len __af_embeds @ i da_get da_len + 0 == end if 1 __af_all! end
        end
    end
end

# Whether a name is STEM.something.
[*, name:str | stem:str] -> [* | bool]
word __af_called?
    let name:str stem:str in
        name.len stem.len > and-if name stem starts_with? end and-if name.ptr stem.len + u8@ '.' == end
    end
end

# A file of a test, not a program: of those beside it the ones it is called after, or all.
[* | path:str] -> [*]
word __af_beside
    0 let p:str found in
        2 for round in
            __af_files@ strlist_len for i in
                i __af_path let f:str in
                    f ".sl" ends_with? and-if f path_dir p path_dir streq end and-if
                        round or-if p path_base f path_stem __af_called? end
                    end if i __af_mark 1 found! end
                end
            end
            found if ret end
        end
    end
end

# What the changed files can make fail, in place of what an earlier call said: then ask affected?.
[* | changed:List(str)] -> [*]
word affected_from
    0 __af_all!  __af_hit@ da_len for i in __af_hit@ i 0 da_set_at end
    let changed in changed strlist_len for i in changed i strlist_get __af_changed end end
    "selfhost/l2s.sl" affected? if 1 __af_all! end
end

# Whether everything has to be tested: the compiler can be another one.
[*] -> [* | bool]
word affected_all? __af_all @ end

[* | path:str] -> [* | bool]
word affected?
    __af_all @ if 2drop 1 ret end
    __af_find dup 0 < if drop 1 ret end
    __af_hit@ swap da_get
end

# The files that differ from the commit, also those git does not know yet.
[* | commit:str] -> [* | changed:List(str)]
word affected_since
    let commit:str in
        "diff --name-only --no-renames" split_ws commit strlist_push __af_git
        "ls-files --others --exclude-standard -- stdlib tools/*.sl tools/*/*.sl tests/*.sl selfhost/*.sl docs examples/*.sl" split_ws __af_git
        strlist_extend
    end
end

# All paths of the repository that it knows.
[*] -> [* | paths:List(str)]
word affected_files __af_files@ end
