import stdlib.sl
import io.sl
import linux.sl

# dump takes the first element from the stack
# and prints that much consequent elements
# from the stack while not modifying it

#dump [* | n] -> [*]
# Prints the top n cells of the data stack, top first, one per line, and
# leaves the stack as it was.  Exactly n cells are printed, also past the
# values on the stack.
word dump
	1 swap
	for
		dup pick
		puti cr
		1 +
	end
	drop
end

#rdump [* | n] -> [*]
# dump return stack
word rdump
	1 swap
	for
		dup rpick
		puti cr
		1 +
	end
	drop
end

#fdump [* | n] -> [*]
# Prints the top n cells on one line in stack effect notation, deepest
# first, and leaves the stack as it was.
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

#frdump [* | n] -> [*]
# Prints the top n return stack cells on one line in stack effect
# notation, deepest first.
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

#exec_word_ptr [*, args ... | ptr] -> [*, results ...]
# Runs the word ptr points to: its effect is the call's.
:asm exec_word_ptr {
	mov rax, [r12]
	add r12, 8
	lea rbx, [rel .ret]
	push rbx
	jmp rax
.ret:
}
;

#trace [*, args ... | ptr] -> [*, results ...]
# Runs the word at ptr (as exec_word_ptr) and prints, on stdout, the stack
# depth and every stack cell before and after it, then the change in depth.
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

	1 rpick exec_word_ptr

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

#int3 [*] -> [*]
# Executes the int3 breakpoint instruction: a debugger stops here, and
# without one the program dies of SIGTRAP.
:asm int3 {
	int3
}
;

#abort [*] -> [*]
# Prints "abort" to stderr and exits with status 1.
word abort
	"abort" eputs
	1 exit
end
noreturn

#abort_msg [*, msg_addr | msg_len] -> [*]
# Prints the message and a newline to stderr and exits with status 1.
word abort_msg
	eputs
	1 exit
end
noreturn

#assert [* | cond] -> [*]
# Does nothing when cond is nonzero; otherwise prints "assertion failed"
# to stderr and exits with status 1.
word assert
	if
	else
		"assertion failed" abort_msg
	end
end

#assert_msg [*, msg_addr, msg_len | cond] -> [*]
# Drops the message when cond is nonzero; otherwise prints it to stderr
# and exits with status 1.
word assert_msg
	if
		2drop
	else
		abort_msg
	end
end

#catch_runtime_error [* | ptr] -> [* | signal]
# Runs ptr in a forked child process and reports how it ended.
# Returns:
# - 0 when the child exits with status 0 (or ptr returns)
# - the signal number when a signal ends it (e.g. 11 for SIGSEGV)
# - 256 + the status when it exits with another (abort, a failed assert,
#   `1 exit`: 257)
# - negative errno on fork/wait4 failure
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
			exec_word_ptr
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

#try_call [* | ptr] -> [* | ok]
# catch_runtime_error as a flag (except.sl's try ... catch is the block
# that catches a throw):
# - returns 1 if ptr returns (or exits with status 0)
# - returns 0 if ptr crashes, exits with another status, or syscall-level
#   errors occur
# Note: ptr executes in a forked child, so side effects are isolated.
word try_call
	catch_runtime_error
	0 ==
end

#try_with_error [* | ptr] -> [*, signal | ok]
# Returns both catch_runtime_error's code and success flag (ok is
# top-of-stack).
word try_with_error
	catch_runtime_error
	dup 0 ==
end

