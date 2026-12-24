import ../../stdlib/stdlib.sl

# A stack-effect count that is not a number is an error, not a silent 0.

word f 1 end
stack-effect f 1x 1

word main 0 end
