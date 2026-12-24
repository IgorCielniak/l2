# changed - tells which files of a directory changed since the last time
#
#   changed [-n] [-s SNAPSHOT] DIR [-- COMMAND ARGS...]
#
# Prints each new, changed and deleted file under DIR, and keeps the files'
# SHA-256 sums in the snapshot (.changed in the current directory, or -s), in
# the format of sha256sum.  With a command, it runs the command once with
# the new and changed files as its last arguments.  The snapshot is written
# only when the command worked, so a failed run is done again; -n never
# writes it.  Exit status: 0, the command's, or 2 on an error.
#
# The program of docs/tutorials/files.md.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import hash.sl
import smap.sl
import fmt.sl
import errno.sl
import process.sl
import argparse.sl
import gvars.sl

global old              # path -> its hash in the snapshot (an address)
global now              # the new snapshot's text
global touched          # the new and changed files, a string list
sized_global digest 64

#fatal [*, path, path_len | err] -> [*]
# Ends the program with "changed: PATH: why" and status 2.
word fatal
  strerror "changed: %s: %s\n" eprintf
  2 exit
end
noreturn

#load-snapshot [*, path | path_len] -> [*]
# Fills the map old; a missing snapshot is an empty one.
word load-snapshot
  let path:str in
    path file_read not if
      nip dup ENOENT neg == if drop ret end
      path rot fatal
    end
    # (the text stays: the map's hashes are views of it)
    lines strlist_foreach
      let line:str in
        line.len 66 > if old @ line.ptr 66 + line.len 66 - line.ptr smap_set drop end
      end
    end
  end
end

#tell [*, path, path_len, what | what_len] -> [*]
# Prints the path with what happened to it, and keeps the path.
word tell
  let path:str what:str in
    what path "%-8s %s\n" printf
    touched @ path str_copy strlist_push touched!
  end
end

#check-file [*, path | path_len] -> [*]
# Compares the file's hash with the snapshot's and adds it to the new one.
word check-file
  let path:str in
    path file_read not if nip path rot fatal end
    2dup digest sha256_hex 2drop str_free
    old @ path smap_get
    let hash known in
      drop
      known if
        hash 64 digest 64 streq not if path "changed" tell end
        old @ path smap_remove 2drop
      else
        path "new" tell
      end
    end
    now @ digest 64 strbuf_append "  " strbuf_append path strbuf_append "\n" strbuf_append now!
  end
end

#visit [*, path, path_len | type] -> [*]
# One entry of the walk: only plain files count.
word visit
  DT_REG == if check-file else 2drop end
end

#collect [*, sl, key, key_len | value] -> [* | sl]
word collect drop strlist_push end

#deleted [*] -> [*]
# What is left in old is gone from the directory.
word deleted
  strlist_new old @ q( collect ) smap_each
  strlist_sort strlist_foreach "deleted" "%-8s " printf puts end
end

#run-command [* | ap] -> [* | code]
# The command after DIR, with the touched files: 0 when there is none.
word run-command
  let ap in
    ap ap_pos_len 2 < touched @ strlist_len 0 == or if 0 ret end
    ap 1 ap_pos cmd_new
    let cmd in
      defer cmd cmd_free end
      ap ap_pos_len 2 - for i in cmd ap i 2 + ap_pos cmd_arg drop end
      touched @ strlist_foreach cmd -rot cmd_arg drop end
      cmd cmd_run
    end
  end
end

#options [*] -> [* | ap]
# The command line, read (the program ends when it is wrong).
word options
  "changed" "Tells which files of a directory changed since the last time." ap_new
  "dry-run" 'n' "do not write the snapshot" ap_flag
  "snapshot" 's' "the snapshot file (default .changed)" ap_option
  "dir" "the directory to look at" ap_positional
  dup ap_parse
  match
    [AP_OK] =>
    [AP_HELP] => 0 exit
    [_] => 2 exit
  end
end

word main
  64 smap_new old!
  4096 strbuf_new now!
  strlist_new touched!
  options
  let ap in
    ap "snapshot" ".changed" ap_get_or
    ap "dir" ap_get drop
    let snapshot:str dir:str in
      snapshot load-snapshot
      dir q( visit ) walk
      let res in res 0 < if dir res fatal end end
      deleted
      ap run-command
      let code in
        code 0 != if "changed: the command failed" eputs code ret end
      end
      ap "dry-run" ap_flag? not if
        snapshot now @ strbuf_str file_write_atomic
        let res in res 0 < if snapshot res fatal end end
      end
    end
  end
  0
end
