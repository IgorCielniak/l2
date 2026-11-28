import stdlib/stdlib.sl
import stdlib/io.sl

# Test ifdef: TESTFLAG is defined via -D TESTFLAG
ifdef TESTFLAG
word show_flag
    "flag_on" puts
end
endif

# Test ifndef: NOPE is NOT defined
ifndef NOPE
word show_nope
    "nope_off" puts
end
endif

# Test ifdef with elsedef
ifdef TESTFLAG
word branch
    "yes" puts
end
elsedef
word branch
    "no" puts
end
endif

# Test nested: inner depends on outer
ifdef TESTFLAG
ifndef NOPE
word nested
    "nested_ok" puts
end
endif
endif

word main
    show_flag
    show_nope
    branch
    nested
    0
end
