import ../../stdlib/stdlib.sl
import ../../stdlib/str.sl
import ../../stdlib/strs.sl
import ../../stdlib/fs.sl
import ../../stdlib/build.sl

# build-glob with links (one to nothing is no path), a pattern that finds a path more
# than once, hidden names and parts without glob characters.

[* | pattern:str] -> [*]
word show
    2dup write_buf ":" write_buf build-glob
    let found in
        found strlist_len for i in " " write_buf found i strlist_get write_buf end cr
        found build-list-free
    end
end

[* | path:str] -> [*]
word touch "" file_write ignore end

[*] -> [* | int]
word main
    "/tmp/l2_glob_" mkdtemp ignore let dir:str in
        dir chdir ignore
        "sub/.hid" mkdir_p ignore "two" mkdir_p ignore
        "a.x" touch "b.x" touch ".h.x" touch "sub/c.x" touch "sub/.hid/d.x" touch "two/e.x" touch
        "nowhere" drop "gone.x" drop syscall.symlink drop
        "a.x" drop "good.x" drop syscall.symlink drop
        "sub" drop "link" drop syscall.symlink drop
        "*" show "*.x" show "**/*.x" show "**/**/*.x" show "**/**" show "nodir/**" show
        "link/*" show "gone.x" show "gone.x/*" show "*/c.x" show ".*" show "*/../*.x" show "a.x/*" show
        "/tmp" chdir ignore
        dir rm_tree ignore dir str_free
    end
    0
end
