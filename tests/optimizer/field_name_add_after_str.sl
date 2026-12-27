# V p.x+! after a field of two cells was read in the same word, where the word
# that reads p.x is made already: its write is one of a field of one cell.
# (Whether the + is a float's is looked for in what the word did so far, the
# other field's word last.)
import stdlib.sl
import float.sl
import str.sl
import hma.sl

struct Pane field now int field title str field at float end

# (a word the program makes itself; a library's are made before, too)
word Pane.now@ 0 + @ end

word later let p:Pane in 1.5 p.at@ f+ p.at! p.now@ 1 + p.now! end end

word both let p:Pane k in
    2.5 p.at+!
    p.title@ puts
    1000000 p.now+!
    p.title@ puts
    k p.now+!
    p.now@ puti cr
    p.at@ 4.0 f== puti cr
end end

word main
    Pane.size halloc as Pane let p:Pane in
        5 p.now! "pane" p.title! 0.0 p.at!
        p later
        p 20 both
        p hfree
    end
    0
end
