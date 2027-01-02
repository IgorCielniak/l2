# term - ANSI terminal control sequences, written to stdout
#
#   term_enter           # alternate screen, cursor hidden
#   term_clear_home      # each frame: clear, then draw from the top left
#   ...
#   term_leave           # cursor shown, back to the normal screen
#
# Raw keyboard input (no echo, no line buffering) is in termios.sl.

import stdlib.sl
import termios.sl
import strbuf.sl

# Switches to the alternate screen (the normal screen is kept for later).
[*] -> [*]
word term_alt_screen_on "\e[?1049h" write_buf end

# Returns to the normal screen.
[*] -> [*]
word term_alt_screen_off "\e[?1049l" write_buf end

# Hides the cursor.
[*] -> [*]
word term_cursor_hide "\e[?25l" write_buf end

# Shows the cursor again.
[*] -> [*]
word term_cursor_show "\e[?25h" write_buf end

# Clears the whole screen (the cursor does not move).
[*] -> [*]
word term_clear "\e[2J" write_buf end

# Moves the cursor to the top left corner.
[*] -> [*]
word term_home "\e[H" write_buf end

# Clears the screen and moves the cursor to the top left corner
# (term_clear, then term_home).
[*] -> [*]
word term_clear_home "\e[2J\e[H" write_buf end

# Moves the cursor to row, col (both counted from 1).
[*, row:int | col:int] -> [*]
word term_goto
    let row col in
        48 blk_alloc
        let b in
            b 27 u8! b 1 + 91 u8!
            b 2 + row 10 0 uint>buf
            dup 59 u8! 1 +
            col 10 0 uint>buf
            dup 72 u8! 1 +
            b - b swap write_buf
            b 48 blk_free
        end
    end
end

# The alternate screen with the cursor hidden, for full-screen programs.
[*] -> [*]
word term_enter term_alt_screen_on term_cursor_hide end

# Undoes term_enter.
[*] -> [*]
word term_leave term_cursor_show term_alt_screen_off end

# ---------------------------------------------------------------------------
#  Size and colour
# ---------------------------------------------------------------------------

# The size of the terminal on fd (TIOCGWINSZ), or 0 0 when fd is not a
# terminal.
[* | fd:Fd] -> [*, rows:int | cols:int]
word term_size
    8 blk_alloc
    let fd ws in
        fd 21523 ws syscall.ioctl 0 == if
            ws u16@ ws 2 + u16@
        else
            0 0
        end
        ws 8 blk_free
    end
end

# Whether colour should be written to fd: it is a terminal, NO_COLOR is
# not set to something (https://no-color.org) and TERM is not dumb.
[* | fd:Fd] -> [* | bool]
word term_color?
    isatty not if 0 ret end
    "NO_COLOR" getenv if nip 0 > if 0 ret end else 2drop end
    "TERM" getenv if "dumb" streq not else 2drop 1 end
end

const SGR_RESET 0
const SGR_BOLD 1
const SGR_DIM 2
const SGR_ITALIC 3
const SGR_UNDERLINE 4
const SGR_REVERSE 7
const SGR_BLACK 30
const SGR_RED 31
const SGR_GREEN 32
const SGR_YELLOW 33
const SGR_BLUE 34
const SGR_MAGENTA 35
const SGR_CYAN 36
const SGR_WHITE 37
const SGR_DEFAULT 39

# Writes the select-graphic-rendition sequence ESC [ code m: a colour
# (SGR_RED, ...; add 10 for the background, 60 for the bright ones) or a
# style (SGR_BOLD, ...; SGR_RESET for none).
[* | code:int] -> [*]
word term_sgr "\e[" write_buf puti "m" write_buf end

# Appends the sequence term_sgr writes.
[*, sb:ptr | code:int] -> [* | sb:ptr]
word strbuf_append_sgr
    swap "\e[" strbuf_append swap strbuf_append_int 109 strbuf_append_char
end

# Writes SGR_RESET: no colour, no style.
[*] -> [*]
word term_reset "\e[0m" write_buf end
