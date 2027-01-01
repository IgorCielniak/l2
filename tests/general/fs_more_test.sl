# fs.sl's newer words: path_normalize, is_absolute?, path_relative,
# mkdtemp, file_write_atomic, chmod, file_mtime_ns, copy_file,
# is_symlink?, walk, realpath, path_abs, getcwd, chdir, temp_file, rm_tree.

import stdlib.sl
import fs.sl
import str.sl
import rand.sl
import time.sl
import process.sl
import arr.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end
word qq 34 putc write_buf 34 putc 32 putc end
word qf 2dup qq str_free end
global root
global rootn
word rel root @ rootn @ path_relative end
word visit let p pn type in p pn rel qf type puti cr end end
word main
  "/a/./b//c/../d/" path_normalize qf "a/../../b" path_normalize qf "" path_normalize qf "/.." path_normalize qf "./x/" path_normalize qf cr
  "/x" is_absolute? puti "x" is_absolute? puti cr
  "/a/b/c" "/a/x" path_relative qf "/a/b" "/a/b" path_relative qf "/a" "/a/b/c" path_relative qf "/x/y" "/" path_relative qf cr
  # (an empty path with no memory behind it: no byte of it is read)
  0 0 path_base qq 0 0 path_dir qq 0 0 path_ext qq cr
  "l2test-" mkdtemp as int puti
  let d dn in
    d dn "l2test-" index_of 0 >= puti cr
    d root! dn rootn!
    d dn "sub/deep" path_join 2dup mkdir_p as int puti str_free
    d dn "a.txt" path_join d dn "sub/b.txt" path_join
    let aa an ba bn in
      aa an "hello" file_write_atomic as int puti aa an file_size either puti
      aa an 384 chmod as int puti aa an file_mode ignore 511 band puti
      aa an file_mtime_ns either 0 > puti
      aa an ba bn copy_file as int puti ba bn file_read ignore qf
      ba bn file_mode ignore 511 band puti
      ba bn is_symlink? puti
      # a symbolic link to b.txt, beside it
      d dn "sub/link" path_join let la ln in
        "b.txt" drop la syscall.symlink puti
        la ln is_symlink? puti
        la ln str_free
      end
      aa an str_free ba bn str_free
    end
    cr
    d dn q( visit ) walk as int puti cr
    # the real path, the same by another way; an absolute path as it is
    d dn realpath as int puti
    d dn "sub/.." path_join 2dup realpath as int puti 2swap str_free
    let ra rn sa sn in
        ra rn sa sn streq puti
        d dn path_abs 2dup d dn streq puti str_free
        # chdir there: getcwd is that real path
        getcwd d dn chdir as int puti getcwd 2dup ra rn streq puti str_free
        2dup chdir as int puti str_free
        ra rn str_free sa sn str_free
    end
    cr
    "pre" temp_file ignore dup 0 > puti close ignore 2dup exists? puti 2dup unlink as int puti str_free cr
    d dn rm_tree as int puti d dn exists? puti cr
    d dn str_free
  end
  0
end
