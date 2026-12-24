# todo - a to-do list in the terminal
#
#   todo [FILE]         (todo.txt)
#
# The program of docs/tutorials/terminal_app.md.

import stdlib.sl
import fmt.sl
import app.sl

#run [* | app:App] -> [*]
# Draws, waits for a key, does it, until one says to quit.
word run
  let app:App in
    tui_term_size tui_screen_new let scr in
      while app.quit@ not do
        app scr App.draw  scr tui_render
        -1 tui_read_key let key in
          key TUI_KEY_RESIZE == if scr tui_term_size tui_screen_resize else app key App.key end
        end
      end
      scr tui_screen_free
    end
  end
end

word main
  argc 1 > if 1 arg else "todo.txt" end let path:str in
    path App.new let app:App in
      defer app App.free end
      app.error@ if path app.error@ strerror "todo: %s: %s\n" eprintf 1 ret end
      tui_init not if "todo: this needs a terminal" eputs 2 ret end
      tui_guard
      1 tui_mouse
      app run
      tui_end
    end
  end
  0
end
