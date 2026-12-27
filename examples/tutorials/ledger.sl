# ledger - a small bank ledger that reads commands from standard input
#
#   deposit N     adds N to the balance
#   withdraw N    takes N out (refused when the balance is too small)
#   balance       prints the balance
#   history       prints each accepted amount, numbered from 1
#
# Blank lines and lines that start with # are skipped.  A bad line is
# reported with its number and the program goes on.  The exit status is
# the number of bad lines.
#
# The program of docs/tutorials/control_flow.md.
#
#   l2 run examples/tutorials/ledger.sl < examples/tutorials/ledger.stdin

import stdlib.sl
import str.sl
import bufio.sl
import dyn_arr.sl
import gvars.sl

# The errors, as negative codes.
const E_COMMAND -1
const E_NUMBER -2
const E_FUNDS -3

global balance
global history          # a dyn_arr of the accepted amounts
global bad-lines

#error-text [* | code] -> [*, addr | len]
# What went wrong, for a negative code.
word error-text
  dup E_COMMAND == if drop "unknown command"
  elif dup E_NUMBER == if drop "not a positive number"
  elif dup E_FUNDS == if drop "not enough money"
  else drop "error"
  end
end

#amount [*, addr | len] -> [* | n]
# The positive number in the text, or E_NUMBER.
word amount
  trim parse_int not if drop E_NUMBER ret end
  dup 0 <= if drop E_NUMBER end
end

#deposit [*, addr | len] -> [* | n]
# Adds the amount to the balance: 0, or a negative code.
word deposit
  amount ?ret
  dup balance+!
  history @ swap da_push drop
  0
end

#withdraw [*, addr | len] -> [* | n]
# Takes the amount out: 0, or a negative code.
word withdraw
  amount ?ret
  let n in
    n balance @ > if E_FUNDS ret end
    n neg balance+!
    history @ n neg da_push drop
  end
  0
end

#show-history [*] -> [*]
# Each amount with its number, then the count.
word show-history
  history @ da_len
  let n in
    n for i in
      i 1 + puti ": " write_buf
      history @ i da_get puti cr
    end
    n puti " entries" puts
  end
end

#run-command [*, addr | len] -> [* | n]
# Runs one line's command: 0, or a negative code.
word run-command
  ' ' str_cut drop             # command, then the rest of the line
  let cmd:str arg:str in
    cmd match
      ["deposit"] => arg deposit
      ["withdraw"] => arg withdraw
      ["balance"] => "balance: " write_buf balance @ puti cr 0
      ["history"] => show-history 0
      [_] => E_COMMAND
    end
  end
end

#skip? [*, addr | len] -> [* | flag]
# Whether the line is blank or a comment.
word skip?
  trim
  let s:str in
    s.len 0 == if 1 ret end
    s.ptr u8@ '#' ==
  end
end

word main
  16 da_new history!
  defer history @ da_free end
  0 4096 br_new 0
  let reader number in
    defer reader br_free end
    while reader br_line do
      number 1 + number!
      let line:str in
        line skip? if continue end
        line run-command
        dup 0 < if
          "line " write_buf number puti ": " write_buf error-text puts
          1 bad-lines+!
        else
          drop
        end
      end
    end
    2drop
  end
  bad-lines @
end
