extern eval 2 0
extern eval_file 2 0
extern l2_eval_program_mode 1 0
import stdlib.sl

# Without program mode eval'd code sees what its compile-time code did (the
# global it bumped, the output it printed); in program mode it runs as a
# compiled program: compile-time output goes to stderr, data starts as
# declared.
word main
    0 l2_eval_program_mode
    "tests/general/import_helpers/program_mode_prog.sl" eval_file
    "show" eval
    1 l2_eval_program_mode
    "tests/general/import_helpers/program_mode_prog.sl" eval_file
    "show" eval
    0 l2_eval_program_mode
    0
end
