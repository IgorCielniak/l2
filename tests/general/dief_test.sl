import stdlib.sl
import fmt.sl

# dief: die with a printf-style message ("error: ", the text, a newline on
# stderr) and exit status 1.
word main
    "before" puts
    "list" 9 2 "%s index %d out of range (length %d)" dief
    "not reached" puts
    0
end
