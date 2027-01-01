# shortid - gives each line of its input a short name of six letters and digits
#
#   shortid [FILE] < names.txt
#   shortid --version
#
# Prints "ID NAME" for each line, or writes it to FILE.  The same name always
# gets the same ID.  Two names can get one ID: that is reported, and the exit
# status is then 1.
#
# The program of docs/tutorials/modifiers_and_plugins.md.  build.sl builds it.

import stdlib.sl
import bufio.sl
import strbuf.sl
import hashmap.sl
import fmt.sl
import fs.sl
import errno.sl
import lang/gvars.sl

# The build's (build.sl gives it with the plugin stamp), else this one.
[*] -> [* | s:str]
priority -1
word version "development" end

global names
global clashes

# stat LABEL: the word's number is a line of print-stats.
[* | h:any] -> [*]
word stat-h "stat" ct-parser-consume token-lexeme ct-def-tag end
compile-only

# Makes stat a modifier that stands after the word.
[*] -> [*]
word modifiers "stat" "stat-h" "suffix" list-new "word" list-append ct-modifier-define end
compile-only
compile-time modifiers

# base multiplied by itself, n times.
[*, base:int | n:int] -> [* | r:int]
word power let base n in 1 n for base * end end end pure

# The FNV-1a hash of the text.
[* | s:str] -> [* | hash:int]
word fnv1a
  let s:str in
    0xcbf29ce484222325
    s.len for i in s.ptr i + u8@ bxor 0x100000001b3 * end
  end
end
wrapping

# 0 to 9, then a to z.
[* | d:int] -> [* | char:int]
inline word digit dup 10 < if '0' + else 10 - 'a' + end end

# A number that six digits can write.
[* | hash:int] -> [* | n:int]
word short-id 36 6 power u% end

# The number as six digits of base 36.
[*, sb:ptr | n:int] -> [* | sb:ptr]
word add-id
  let n in
    36 5 power
    let unit in
      while unit do
        n unit / 36 % digit strbuf_append_char
        unit 36 / unit!
      end
    end
  end
end

# How many lines were read.
[*] -> [* | n:int]
word names-read names@ end stat "names"

# How many IDs were taken already.
[*] -> [* | n:int]
word ids-taken clashes@ end stat "clashes"

# Defines print-stats: a line on stderr for each word marked with stat.
[*] -> [*]
word gen-print-stats
  "word print-stats " let source in
    "stat" ct-defs-tagged let words in
      words list-length for i in
        words i list-get let h in
          source h ct-tags-of "stat" map-get drop string-append " " string-append
          h ct-def-name string-append " \"%s: %d\n\" eprintf " string-append source!
        end
      end
    end
    source "end" string-append ct-def-register-source drop
  end
end
compile-only
compile-time gen-print-stats

# "ID NAME" and a newline; seen has the hash each ID was given for.
[*, sb:ptr, seen:Map(int int) | name:str] -> [* | sb:ptr]
word add-line
  let sb seen:Map(int int) name:str in
    name fnv1a dup short-id let hash n in
      seen n hm_find if hash != if 1 clashes+! end else drop end
      seen n hash hm_set drop
      sb n add-id " " strbuf_append name strbuf_append "\n" strbuf_append
    end
  end
  1 names+!
end

word main
  argc 1 > if 1 arg "--version" streq if version puts 0 ret end end
  0 as Fd 4096 br_new 1024 strbuf_new 1024 hm_new
  let reader sb seen:Map(int int) in
    reader foreach let line:str in sb seen line add-line sb! end end
    argc 1 > if
      1 arg sb strbuf_str file_write
      dup if strerror "shortid: %s\n" eprintf 2 ret end drop
    else
      sb strbuf_str write_buf
    end
    seen hm_free sb strbuf_free reader br_free
  end
  print-stats
  clashes@ 0 !=
end
