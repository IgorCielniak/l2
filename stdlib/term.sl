# term - ANSI terminal control sequences, written to stdout
#
#   term_enter           # alternate screen, cursor hidden
#   term_clear_home      # each frame: clear, then draw from the top left
#   ...
#   term_leave           # cursor shown, back to the normal screen
#
# Raw keyboard input (no echo, no line buffering) is in termios.sl.

import stdlib.sl

#term_alt_screen_on [*] -> [*]
# Switches to the alternate screen (the normal screen is kept for later).
word term_alt_screen_on "\e[?1049h" write_buf end

#term_alt_screen_off [*] -> [*]
# Returns to the normal screen.
word term_alt_screen_off "\e[?1049l" write_buf end

#term_cursor_hide [*] -> [*]
# Hides the cursor.
word term_cursor_hide "\e[?25l" write_buf end

#term_cursor_show [*] -> [*]
# Shows the cursor again.
word term_cursor_show "\e[?25h" write_buf end

#term_clear [*] -> [*]
# Clears the whole screen (the cursor does not move).
word term_clear "\e[2J" write_buf end

#term_home [*] -> [*]
# Moves the cursor to the top left corner.
word term_home "\e[H" write_buf end

#term_clear_home [*] -> [*]
# Clears the screen and moves the cursor to the top left corner
# (term_clear, then term_home).
word term_clear_home "\e[2J\e[H" write_buf end

#term_goto [*, row | col] -> [*]
# Moves the cursor to row, col (both counted from 1).
word term_goto
    swap "\e[" write_buf puti ";" write_buf puti "H" write_buf
end

#term_enter [*] -> [*]
# The alternate screen with the cursor hidden, for full-screen programs.
word term_enter term_alt_screen_on term_cursor_hide end

#term_leave [*] -> [*]
# Undoes term_enter.
word term_leave term_cursor_show term_alt_screen_off end
