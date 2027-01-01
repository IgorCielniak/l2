# The language's marks (modifiers): what is written before a definition or after its end and
# changes it, or says what it does.  The compiler carries this text and reads it before a
# program, as it does blocks.sl: which there are is said here, what a flag does is the
# compiler's.  Marks of your own are made the same way (modifier-word, control.sl), or with
# code (ct-modifier-define, modifiers.sl); importing this file changes nothing.
import control.sl

# `inline word`, `inline :asm`: copied into every caller.
modifier-word inline before word :asm preserve   sets inline ;
# `preserve word`: kept when nothing calls it.
modifier-word preserve before word :asm          sets preserve ;
# `priority N`: of two definitions of a name the one with the higher stays.
modifier-word priority before                    number priority ;

# `end immediate`: run where the compiler reads it.
modifier-word immediate after                    sets immediate ;
# `end compile-only`: for compile-time code; no part of the program.
modifier-word compile-only after                 sets compile-only ;
# `end runtime`: not for compile-time code.
modifier-word runtime-only after                 sets runtime-only ;
modifier-word runtime after                      sets runtime-only ;
# `end noinline`: never copied into its callers, nor its calls of itself made a loop.
modifier-word noinline after                     sets noinline ;
# `end noreturn`: a call of it does not come back.
modifier-word noreturn after                     sets noreturn ;
# `end returns-twice`: a call of it may come back again later (get_addr's).
modifier-word returns-twice after                sets returns-twice ;
# `end must-use`: what it leaves is not to be dropped.
modifier-word must-use after                     sets must-use ;
# `end pure`: writes no memory and makes no system call; done at compile time where it can be.
modifier-word pure after                         sets pure ;
# `end wrapping`: its arithmetic may overflow (--check-overflow).
modifier-word wrapping after                     sets wrapping ;
# `end takes-format`: its last input is a printf format, checked.
modifier-word takes-format after                 sets takes-format ;
# `end throws`: a call of it may be left by a throw, or not come back (throw, gen_next, yield);
# a word that calls one is known to be one itself.
modifier-word throws after                       sets throws ;

# What the checks are told where the code does not show it:

# `end allocator NAME`: what is `own` in its effect is memory of NAME's (halloc and hfree are
# `allocator heap`): made or freed by it, and only given back to the allocator it is from
# (`any`: from which one the code does not show).
modifier-word allocator after                    name allocator ;
# `end known-as WORD`: it does what the library's WORD does with the same cells, and the
# compiler takes it for that (`known-as +`: its overflow is checked, as +'s is).
modifier-word known-as after                     name known-as ;
