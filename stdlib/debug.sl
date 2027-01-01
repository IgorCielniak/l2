import stdlib.sl
import core/io.sl
import core/linux.sl

# dump takes the first element from the stack
# and prints that much consequent elements
# from the stack while not modifying it

# Prints the top n cells of the data stack, top first, one per line, and
# leaves the stack as it was.  Exactly n cells are printed, also past the
# values on the stack.
[* | n:int] -> [*]
word dump
	1 swap
	for
		dup pick
		puti cr
		1 +
	end
	drop
end

# dump return stack
[* | n:int] -> [*]
word rdump
	1 swap
	for
		dup rpick
		puti cr
		1 +
	end
	drop
end

# Prints the top n cells on one line in stack effect notation, deepest
# first, and leaves the stack as it was.
[* | n:int] -> [*]
word fdump
	"[*" write_buf
	dup
	while dup 0 > do
		dup 1 == if " | " write_buf else ", " write_buf end
		dup 1 + pick puti
		1 -
	end
	2drop
	"]\n" write_buf
end

# Prints the top n return stack cells on one line in stack effect
# notation, deepest first.
[* | n:int] -> [*]
word frdump
	"[*" write_buf
	dup
	while dup 0 > do
		dup 1 == if " | " write_buf else ", " write_buf end
		dup 1 - rpick puti
		1 -
	end
	2drop
	"]\n" write_buf
end

# Runs the word at ptr (as call) and prints, on stdout, the stack
# depth and every stack cell before and after it, then the change in depth.
[*, args ... | ptr] -> [*, results ...]
word trace
	>r
	depth >r

	"trace before depth: " write_buf
	r@ puti cr
	"trace before elements:\n" write_buf
	r@ dup 0 > if
		dump
	else
		drop
		"<empty>\n" write_buf
	end

	1 rpick call

	depth dup >r
	"trace after depth: " write_buf
	dup puti cr
	"trace after elements:\n" write_buf
	dup 0 > if
		dump
	else
		drop
		"<empty>\n" write_buf
	end

	r> r>
	2dup -
	"trace delta: " write_buf
	dup 0 >= if
		"+" write_buf
	end
	dup puti
	" (before " write_buf
	1 pick puti
	", after " write_buf
	2 pick puti
	")\n" write_buf
	drop drop drop
	rdrop
end

# Executes the int3 breakpoint instruction: a debugger stops here, and
# without one the program dies of SIGTRAP.
[*] -> [*]
:asm int3 { int3 }
;

# Prints "abort" to stderr and exits with status 1.
[*] -> [*]
word abort
	"abort" eputs
	1 exit
end
noreturn

# Prints the message and a newline to stderr and exits with status 1.
[*, msg_addr:ptr | msg_len:int] -> [*]
word abort_msg
	eputs
	1 exit
end
noreturn

# Does nothing when cond is nonzero; otherwise prints "assertion failed"
# to stderr and exits with status 1.
[* | cond:any] -> [*]
word assert
	if
	else
		"assertion failed" abort_msg
	end
end

# Drops the message when cond is nonzero; otherwise prints it to stderr
# and exits with status 1.
[*, msg_addr:ptr, msg_len:int | cond:any] -> [*]
word assert_msg
	if
		2drop
	else
		abort_msg
	end
end

# Runs ptr in a forked child process and reports how it ended.
# Returns:
# - 0 when the child exits with status 0 (or ptr returns)
# - the signal number when a signal ends it (e.g. 11 for SIGSEGV)
# - 256 + the status when it exits with another (abort, a failed assert,
#   `1 exit`: 257)
# - below 0, an error's number, when the fork or the wait fails
[* | ptr] -> [* | signal:int]
word catch_runtime_error
	syscall.fork
	dup 0 < if
		# fork failed: keep errno code, drop callback ptr
		swap drop
	else
		dup 0 == if
			# child: execute callback and exit cleanly if it returns.  The
			# child is not dumpable, so a crash it was made to catch writes
			# no core dump (and wakes no crash reporter).
			drop
			4 0 0 0 0 syscall.prctl drop     # PR_SET_DUMPABLE 0
			call
			0 syscall.exit
		else
			# parent: wait for child and decode wait status
			swap drop
			tls 48 +
			0
			0
			syscall.wait4
			dup 0 < if
			else
				drop
				tls 48 + @
				dup 127 band dup 0 == if
					drop 8 shr 255 band dup 0 != if 256 + end
				else
					nip
				end
			end
		end
	end
end

# catch_runtime_error as a flag (except.sl's try ... catch is the block
# that catches a throw):
# - returns 1 if ptr returns (or exits with status 0)
# - returns 0 if ptr crashes, exits with another status, or syscall-level
#   errors occur
# Note: ptr executes in a forked child, so side effects are isolated.
[* | ptr] -> [* | ok:bool]
word try_call
	catch_runtime_error
	0 ==
end

# Returns both catch_runtime_error's code and success flag (ok is
# top-of-stack).
[* | ptr] -> [*, signal:int | ok:bool]
word try_with_error
	catch_runtime_error
	dup 0 ==
end

