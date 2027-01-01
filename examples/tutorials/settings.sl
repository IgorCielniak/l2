# settings - reads files of `key = value` lines and prints the settings
#
#   settings FILE...
#
# A line `include FILE` reads another file, relative to the one it is in.
# Blank lines and lines starting with # are skipped.  A file that cannot be
# read, or has a bad line, is reported with the place, and the program goes
# on with the next one.  Exit status: 0, 1 when a file failed, 2 when no
# file is given.
#
# The program of docs/tutorials/errors.md.
#
#   l2 run examples/tutorials/settings.sl examples/tutorials/settings/app.conf

import stdlib.sl
import str.sl
import fs.sl
import fmt.sl
import errno.sl
import except.sl
import lang/gvars.sl

const E_SYNTAX 1
const E_DEEP 2
const MAX_DEPTH 8

global depth-now        # how many files are open, one including the next
global file             # the file being read, and the line: for messages
global file-len
global line-no

# Throws an error with the code and the message, after the file and the line.
[*, code:int, addr:ptr | len:int] -> [*]
word fail
  let code why:str in
    code file @ file-len @ line-no @ why "%s:%d: %s" sprintf err_new throw
  end
end
noreturn

# The file's text (a new string).
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word text-of
  let path:str in
    path file_read
    let text:str err in
      err if err as int path err strerror "%s: %s" sprintf err_new throw end
      text
    end
  end
end

# One `key = value` line, printed.
[*, addr:ptr | len:int] -> [*]
word setting
  '=' str_cut not if E_SYNTAX "expected key = value" fail end
  let key:str value:str in
    key trim nip 0 == if E_SYNTAX "the key is missing" fail end
    key trim value trim "%s=%s\n" printf
  end
end

# Prints the settings of the file and of the ones it includes.
[*, path:ptr | path_len:int] -> [*]
word load
  depth-now @ MAX_DEPTH == if E_DEEP "too many includes inside each other" fail end
  file @ file-len @ line-no @
  let path:str old:str old_line in
    1 depth-now+!
    defer -1 depth-now+! old file-len! file! old_line line-no! end
    path text-of
    let text:str in
      defer text str_free end
      path file-len! file!
      0 line-no!
      text lines
      let ls in
        defer ls strlist_free end
        ls foreach
          1 line-no+!
          trim load-line
        end
      end
    end
  end
end

# One line of the file, white space around it removed.
[*, addr:ptr | len:int] -> [*]
word load-line
  let line:str in
    line.len 0 == if ret end
    line "#" starts_with? if ret end
    line "include " strip_prefix if
      # (the name is relative to the file's directory)
      trim file @ file-len @ path_dir 2swap path_from
      let other:str in
        defer other str_free end
        other load
      end
    else
      setting
    end
  end
end

# Loads the file: 0 when it failed, the error reported.
[*, path:ptr | path_len:int] -> [* | bool]
word load-ok?
  let path:str in
    try
      path load 1
    catch                       # [* | err]
      let err in
        err err_msg 2dup eputs str_free
        err err_free
      end
      0
    end
  end
end

word main
  argc 2 < if "usage: settings FILE..." eputs 2 ret end
  0
  argc 1 - for i in
    i 1 + arg load-ok? not if drop 1 end
  end
end
