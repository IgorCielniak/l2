# The tests of todo: its keys and its screen without a terminal, and the
# whole program in a pseudo-terminal.
#
#   l2s test_todo.sl -o test_todo && ./test_todo

import stdlib.sl
import test.sl
import str.sl
import strbuf.sl
import fs.sl
import process.sl
import pty.sl
import app.sl
import ../../../stdlib/tui/vt.sl

[*, path:ptr, path_len:int, want:ptr | want_len:int] -> [*]
word file-is
  let path:str want:str in
    path file_read if 2drop "no file" fail-test ret end
    let text:str in text want assert-str= text str_free end
  end
end

# The screen, 6 rows of 40, after the keys were typed.
[*, app:App, keys:ptr | len:int] -> [*, screen:ptr | len:int]
word after
  let app:App keys:str in
    keys tui_feed
    while tui_pending do app tui_next_key App.key end
    6 40 tui_screen_new let scr in
      app scr App.draw  scr tui_text  scr tui_screen_free
    end
  end
end

# ---------------------------------------------------------------------------
#  The keys and the screen
# ---------------------------------------------------------------------------

suite "keys"

# Each test gets the App of a file of its own, with two items.
before-each
  "/tmp/todo-" temp_file 0 assert= close ignore let path:str in
    path "[ ] milk\n[x] bread\n" file_write ignore
    path App.new
  end
end

after-each
  as App let app:App in
    app.path@ app.path_len@ let path:str in path unlink ignore path str_free end
    app App.free
  end
end

# After the keys the screen holds the text.
[*, app:App, keys:ptr, keys_len:int, want:ptr | len:int] -> [* | app:App]
word shows
  let app:App keys:str want:str in
    app keys after let screen:str in
      screen want assert-contains
      screen str_free
    end
    app
  end
end

test "draws the title, the items and the hints"
  dup "" after let screen:str in
    screen " todo - 1 of 2 done\n [ ] milk\n [x] bread\n\n\n a add  Space done  d delete  q quit\n" assert-str=
    screen str_free
  end
end

test "Space marks an item and writes the file"
  " " "2 of 2 done" shows
  dup App.path@ over App.path_len@ "[x] milk\n[x] bread\n" file-is
end

test "Down, then Space"
  "\e[B " "0 of 2 done" shows
end

test "a, a text and Enter add an item"
  "a eggs \r" " [ ] eggs\n" shows
  dup App.path@ over App.path_len@ "[ ] milk\n[x] bread\n[ ] eggs\n" file-is
end

test "Esc adds nothing"
  "aeggs" " new: eggs" shows
  "\e" "1 of 2 done" shows
end

test "a typed q is a letter"
  "aquince" "new: quince" shows
  dup App.quit@ 0 assert=
end

test "d deletes, down to none"
  "d" "1 of 1 done" shows
  "d" "Nothing to do." shows
  "d " "0 of 0 done" shows
end

test "q quits"
  "q" "todo" shows
  dup App.quit@ 1 assert=
end

test "Ctrl-C and the end of the input quit, also while an item is typed"
  "a" "new:" shows
  dup TUI_KEY_EOF App.key
  dup App.quit@ 1 assert=
  let app:App in 0 app.quit! app end
  dup 3 App.key
  dup App.quit@ 1 assert=
end

test "a file that cannot be written"
  let app:App in
    app.path@ app.path_len@
    "/no/such/dir" app.path_len! app.path!
    app " " "not saved: No such file" shows
    let app:App in app.path_len! app.path! app end
  end
end

end-suite

# ---------------------------------------------------------------------------
#  The whole program
# ---------------------------------------------------------------------------

# Reads what the program draws until the screen holds the text; 0 after
# ten seconds, or when the program is gone.
[*, vt:VT, master:Fd, want:ptr | len:int] -> [* | found:int]
word wait-for
  let vt master:Fd want:str in
    500 for
      master 20 pty_read_all let out:str in vt out vt_feed out str_free end
      vt vt_text drop let screen:str in screen want contains? screen str_free end
      if 1 ret end
    end
    0
  end
end

# The path of the program: TODO=./todo ./test_todo
test "in a terminal"
  "TODO" getenv not if 2drop "TODO does not name the program" skip-test ret end
  let program:str in
    "/tmp/todo-" temp_file 0 assert= close ignore let path:str in
      program cmd_new path cmd_arg let cmd in
        8 50 vt_new let vt in
          cmd 8 50 pty_spawn 0 assert= let pid master:Fd in
            vt master "Nothing to do." wait-for assert-true
            master "aread a book\r" write_all ignore
            vt master "0 of 1 done" wait-for assert-true
            master " q" write_all ignore
            pid wait_code 0 assert=
            vt master "never" wait-for ignore
            vt vt_alt? 0 assert=             # the terminal is as it was
            master close ignore
          end
          vt vt_free
        end
        cmd cmd_free
      end
      path "[x] read a book\n" file-is
      path unlink ignore path str_free
    end
  end
end
