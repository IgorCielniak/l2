import stdlib.sl
import term.sl

# The \e string escape is the single byte ESC (27), and the term.sl words
# write their ANSI sequences.
word main
    "\e" puti cr u8@ puti cr
    "\e[0m" nip puti cr
    term_enter term_clear_home 3 7 term_goto term_leave cr
    0
end
