import stdlib/debug.sl
import stdlib/io.sl

:asm crash_segv {
	mov qword [0], 1
}
;

word no_crash
	123 drop
end

word exits_3
	3 exit
end

word main
	&exits_3 catch_runtime_error puti cr	# 259: exited with status 3
	&exits_3 try_call puti cr			# 0
	&no_crash catch_runtime_error puti cr
	&crash_segv catch_runtime_error puti cr
	&no_crash try_call puti cr
	&crash_segv try_call puti cr
	&crash_segv try_with_error puti cr puti cr
	0
end