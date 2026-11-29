extern eval 2 0
extern eval_file 2 0
extern l2_eval_last_failed 0 1
import stdlib.sl

# eval_file reads a file: `here` names it, and its imports are found next
# to it; its words stay defined for later evals.
word main
    "tests/general/import_helpers/eval_file_prog.sl" eval_file
    puts
    "file_value" eval puti cr
    "tests/general/import_helpers/eval_file_missing.sl" eval_file
    l2_eval_last_failed puti cr
    0
end
