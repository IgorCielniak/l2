# grammars - three parsers made by the compiler from their grammars (peg.sl)
#
#   l2 run examples/grammars.sl                       # the samples below
#   l2 run examples/grammars.sl calc '2 * (3 + 4)'    # a text of your own: calc, ini or json
#   l2 run examples/grammars.sl json "$(cat x.json)"
#
# A grammar stands in the source like a struct does, and becomes words: Calc
# computes while it reads, Ini calls code for each entry and keeps nothing, Json
# makes a tree.  What is wrong in a text is told with its line, its column and
# what could have stood there.
#
# docs/projects/grammars.md builds this program step by step.

import stdlib.sl
import str.sl
import float.sl
import peg.sl

# ---- values: arithmetic -----------------------------------------------------

grammar Calc
    skip [' '\t\n]*
    operators expr -> float = atom
        left "+" { f+ } "-" { f- }
        left "*" { f* } "/" { dup 0.0 f== if "division by zero" peg peg_fail end f/ }
        prefix "-" { fneg }
        right "^" { fpow }
    rule atom "a number" -> float = "(" expr ")" / <[0-9]+ ('.' [0-9]+)?> { str>float drop }
end

# ---- actions with a value of the program's own: INI ---------------------------

struct Counts field sections int field keys int end

grammar Ini with seen:Counts
    rule file = line ('\n' line)*
    rule line = blanks (section / entry / comment)?
    rule section = '[' name:<[^']'\n]+> ']' blanks {
        "section " write_buf name puts
        seen.sections@ 1 + seen.sections!
    }
    rule entry = key:<[A-Za-z0-9_.]+> blanks '=' blanks value:<[^\n]*> {
        "  " write_buf key write_buf ": " write_buf value puts
        seen.keys@ 1 + seen.keys!
    }
    token comment = [';''#'] [^\n]*
    token blanks = [' '\t]*
end

# ---- a tree: a subset of JSON ---------------------------------------------------

grammar Json
    skip [' '\t\r\n]*
    rule value "a value" = object / array / string / number / word
    node object = '{' (member (',' member)*)? '}'
    node member = string ':' value
    node array = '[' (value (',' value)*)? ']'
    node string = text
    token text = '"' <([^'"''\\'\n] / '\\' [^\n])*> '"'
    node number = <'-'? [0-9]+ ('.' [0-9]+)?>
    node word = "true" / "false" / "null"
end

#sum_numbers [* | n:PegNode] -> [* | sum:float]
# The sum of all numbers in the tree.
word sum_numbers
    0.0 let n:PegNode sum:float in
        n.kind@ Json.number == if n.text@ str>float drop ret end
        n.first@ let part:PegNode in
            while part do
                part sum_numbers sum f+ sum!
                part.next@ part!
            end
        end
        sum
    end
end

#calc [* | text:str] -> [*]
# Prints the value of the text, or what is wrong in it.
word calc
    Calc.parse let v:float err:str in
        err nip if err puts err str_free else v f>str_short puts end
    end
end

#ini [* | text:str] -> [*]
# Prints the sections and entries of the text, and how many there are.
word ini
    Counts.size halloc let text:str seen:Counts in
        0 seen.sections! 0 seen.keys!
        text seen Ini.parse let err:str in
            err nip if err puts err str_free else
                seen.sections@ puti " sections, " write_buf seen.keys@ puti " keys" puts
            end
        end
        seen hfree
    end
end

#json [* | text:str] -> [*]
# Prints the text's tree and the sum of its numbers, or what is wrong in it.
word json
    Json.parse let tree:PegNode err:str in
        err nip if err puts err str_free ret end
        256 strbuf_new tree.first@ Json.show let sb in sb strbuf_str puts sb strbuf_free end
        "sum of the numbers: " write_buf tree sum_numbers f>str_short puts
        tree peg_free
    end
end

#samples [*] -> [*]
word samples
    "2 * (3 + 4) - -1.5" calc
    "2 ^ 3 ^ 2 - 10 - 2" calc
    "2 * (3 + " calc
    "1 / (2 - 2)" calc

    "debug = yes\n; the network\n[net]\nport = 8080\nhost = example.org\n[paths]\nlog = /var/log\n" ini
    "[net]\nport 8080\n" ini

    "{\"a\": [1, 2.5, {\"b\": null}], \"c\": \"x \\\" y\"}" json
    "{\"a\": [1, 2,]}" json
end

word main
    argc 1 == if samples 0 ret end
    argc 3 != if "usage: grammars [calc|ini|json TEXT]" eputs 1 ret end
    2 arg 1 arg
    match
        ["calc"] => calc
        ["ini"] => ini
        ["json"] => json
        [_] => 2drop "calc, ini or json" eputs 1 ret
    end
    0
end
