import stdlib.sl
import io.sl
import linux.sl

# dump takes the firts element from the stack
# and prints that much consequent elements
# from the stack while not modifying it

#dump [* | n] -> [*]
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
#dump the stack with additional formatting: [*, a, b | c]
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
#dump the return stack with additional formatting
word frdump
	"[*, " write_buf
	0 1 rot 1 -             # indexes 0 and 1 below the loop's n-1 ... 2
	while dup 2 > do
		dup rpick
		puti
		1 -
		", " write_buf
	end
	rpick puti
	", " write_buf
	rpick puti
	" | " write_buf
	rpick puti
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
:asm int3 {
	int3
}
;

#abort [*] -> [*]
word abort
	"abort" eputs
	1 exit
end

#abort_msg [*, msg_addr | msg_len] -> [*]
word abort_msg
	eputs
	1 exit
end

#assert [* | cond] -> [*]
word assert
	if
	else
		"assertion failed" abort_msg
	end
end

#assert_msg [*, msg_addr, msg_len | cond] -> [*]
word assert_msg
	if
		2drop
	else
		abort_msg
	end
end

#catch_runtime_error [* | ptr] -> [* | signal]
# Runs ptr in a forked child process and reports runtime signal number.
# Returns:
# - 0 when child exits normally
# - positive signal number when child is terminated by a signal (e.g. 11 for SIGSEGV)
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
			mem 56 +
			0
			0
			syscall.wait4
			dup 0 < if
			else
				drop
				mem 56 + @
				128 %
			end
		end
	end
end

#try [* | ptr] -> [* | ok]
# Minimal try-like helper:
# - returns 1 if ptr exits normally
# - returns 0 if ptr crashes or syscall-level errors occur
# Note: ptr executes in a forked child, so side effects are isolated.
word try
	catch_runtime_error
	0 ==
end

#try_with_error [* | ptr] -> [*, signal | ok]
# Returns both raw signal/error code and success flag (ok is top-of-stack).
word try_with_error
	catch_runtime_error
	dup 0 ==
end

