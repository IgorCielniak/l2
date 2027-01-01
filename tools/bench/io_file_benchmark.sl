import stdlib/stdlib.sl
import stdlib/time.sl
import stdlib/fs.sl

# Legacy assembly implementation retained only for the benchmark.
[*, path:ptr, path_len:int, buf:ptr | buf_len:int] -> [* | res:int]
:asm read_file_old {
	mov r14, [r12]
	mov r15, [r12 + 8]
	mov rdi, [r12 + 24]
	add r12, 32
	mov rax, 2
	xor rsi, rsi
	xor rdx, rdx
	syscall
	test rax, rax
	js .done
	mov r8, rax
	mov rax, 0
	mov rdi, r8
	mov rsi, r15
	mov rdx, r14
	syscall
	mov r10, rax
	mov rax, 3
	mov rdi, r8
	syscall
	mov rax, r10
.done:
	sub r12, 8
	mov [r12], rax
	ret
}
;

[*, path:ptr, path_len:int, buf:ptr | len:int] -> [* | res:int]
:asm write_file_old {
	mov r14, [r12]
	mov r15, [r12 + 8]
	mov rdx, [r12 + 16]
	mov rsi, [r12 + 24]
	add r12, 32

	mov rdi, rsi
	mov rsi, 577
	mov rdx, 438
	mov rax, 2
	syscall
	cmp rax, 0
	jl .fail_open
	mov r9, rax

	mov rax, 1
	mov rdi, r9
	mov rsi, r15
	mov rdx, r14
	syscall
	mov r10, rax
	cmp r10, 0
	jl .fail_write

	mov rax, 3
	mov rdi, r9
	syscall

	sub r12, 8
	mov [r12], r10
	ret

.fail_write:
	mov rax, 3
	mov rdi, r9
	syscall
	sub r12, 8
	mov [r12], r10
	ret

.fail_open:
	sub r12, 8
	mov [r12], rax
	ret
}
;

[*, path:ptr, path_len:int, buffer:ptr | buf_len:int] -> [* | any]
word read_file_new
	let path path_len buffer buf_len in
		path O_RDONLY 0 syscall.open
		dup 0 < if
		else
			let fd in
				fd buffer buf_len syscall.read
				let count in
					fd syscall.close drop
					count
				end
			end
		end
	end
end

[*, path:ptr, path_len:int, buf:ptr | buf_len:int] -> [* | any]
word write_file_new
	let path path_len buf buf_len in
		path 577 438 syscall.open
		dup 0 < if
		else
			let fd in
				fd buf buf_len syscall.write
				let count in
					fd syscall.close drop
					count
				end
			end
		end
	end
end

[*, path:ptr, path_len:int, data:ptr, data_len:int | iterations:int] -> [* | ns:int]
word bench_write_old
	let path path_len data data_len iterations in
		monotonic_ns >r
		iterations for
			path path_len data data_len write_file_old drop
		end
		monotonic_ns r> -
	end
end

[*, path:ptr, path_len:int, data:ptr, data_len:int | iterations:int] -> [* | any]
word bench_write_new
	let path path_len data data_len iterations in
		monotonic_ns >r
		iterations for
			path path_len data data_len write_file_new drop
		end
		monotonic_ns r> -
	end
end

[*, path:ptr, path_len:int, buffer:ptr, buf_len:int | iterations:int] -> [* | ns:int]
word bench_read_old
	let path path_len buffer buf_len iterations in
		monotonic_ns >r
		iterations for
			path path_len buffer buf_len read_file_old drop
		end
		monotonic_ns r> -
	end
end

[*, path:ptr, path_len:int, buffer:ptr, buf_len:int | iterations:int] -> [* | any]
word bench_read_new
	let path path_len buffer buf_len iterations in
		monotonic_ns >r
		iterations for
			path path_len buffer buf_len read_file_new drop
		end
		monotonic_ns r> -
	end
end

word main
	5000 let iterations in
		"/tmp/l2_io_file_benchmark.dat" let path path_len in
			"benchmark payload for file IO\n" let data data_len in
				path path_len data data_len write_file_new drop

				"write old ns: " puts
				path path_len data data_len iterations bench_write_old dup puti cr
				"write new ns: " puts
				path path_len data data_len iterations bench_write_new dup puti cr

				path path_len file_size ignore let buf_len in
					buf_len alloc let buffer in
						"read old ns: " puts
						path path_len buffer buf_len iterations bench_read_old dup puti cr
						"read new ns: " puts
						path path_len buffer buf_len iterations bench_read_new dup puti cr
						buffer buf_len free
					end
				end
			end
		end
	end
	0
end