# tools/migrate/rule_errors - the rule errors: what follows the calls of the library's
# words that can fail (a part of tools/migrate/main.sl).
#
# Such a word leaves its values and the error on top of them, an Err that is 0 when all
# went well, where it once left a negative number in the value's place, a flag, or the
# number of bytes written.  The rule writes anew what it knows right after a call:
#
#   close drop                       as  close ignore
#   close 0 < if                     as  close if
#   open_file dup 0 < if ret end     as  open_file ?ret
#   open_file let fd in fd 0 < if    as  open_file let fd err in err if
#   open_file drop                   as  open_file ignore drop
#   file_read if                     as  file_read 0 == if
#   file_read not if                 as  file_read if
#
# and the type Errno as Err.  Each other call is listed: what has the value has to look
# at the error now, which the compiler asks for, except where a count of bytes was
# compared (`write_all n ==`) or a flag was kept.  Run on a program once: it cannot see
# whether the code after a file_read is of before or after.

global re_kinds:Map(str int)  # the words: 1 only an error now, 2 a value and the error, 3 a flag
                              # once and an error now, 4 several values and the error (a smap)

global re_locals:Map(str int)  # the names let and for give in the file

[*, names:str | kind:int] -> [*]
word re-add
    let names:str k in
        names split_ws let ws in
            ws strlist_len for i in re_kinds@ ws i strlist_get k smap_set re_kinds! end
            ws strlist_free
        end
    end
end

[*] -> [*]
word errors-prepare
    512 smap_new re_kinds!
    "set_nonblocking async_write_all async_connect timerfd_set close async_fsync async_stat async_file_write bpf_update bpf_put bpf_delete bpf_read_kernel bpf_read_user bpf_open bpf_load bpf_attach bpf_attach_cgroup net_watch bw_err br_err mmap munmap write_all dns_query_send dns_tcp_query_send signal_handle_fault stack_guard mkdir_mode mkdir mkdir_p rmdir unlink rename file_write file_append chdir chmod copy_file rm_tree walk file_write_atomic inotify_remove map_guard sock_bind sock_connect sock_listen sock_setopt sock_name sock_peer sock_send_all sock_set_timeout tcp_nodelay sock_shutdown poller_add poller_mod poller_remove eventfd_signal execve cmd_exec kill kill_tree raise signal_handle signal_handle_onstack signal_stack signal_ignore signal_default pty_resize sig_block sig_unblock tb_save tb_save_copy tls_handshake tls_write_all uring_submit uring_wait become_user http_send http_respond http_send_async http_respond_async http_listener_open strbuf_read_fd fd_read_all read_stdin realpath mkdtemp fl_open sandbox_cgroup tb_open tb_open_large tls_connect tls_accept"
    1 re-add
    "async_read async_accept timerfd_new poller_wait wait_fd async_open async_read_at async_write_at br_read read input read_all seek getc dns_query_build dns_name_skip dns_answers dns_response_recv dns_tcp_response_recv dns_resolve_tcp dns_resolve_with dns_resolve dns_resolve_sa ev_new ev_on_fd ev_timer ev_signal ev_watch ev_child ev_run_once file_size file_mtime file_mode open_file file_read_into listdir file_mtime_ns inotify_new inotify_add inotify_read live_connect tcp_listen tcp_connect tcp_accept sock_open sock_sendto sock_send sock_recvfrom sock_recv sock_local_port sock_wait sock_recv_exact udp_bind_sa tcp_listen_sa tcp_connect_sa udp_bind udp6_bind tcp6_listen tcp6_connect unix_listen unix_connect poller_new timerfd_read eventfd_new eventfd_read proc_open_stat fork pidfd_open cmd_spawn cmd_spawn_fds signalfd_new signalfd_read thread_spawn_sized thread_spawn tls_read tls_write uring_new http_fetch http_get https_ask"
    2 re-add
    "file_read async_file_read" 3 re-add
    "open_pipe dns_name_read temp_file live_send socketpair waitpid cmd_spawn_pipes pty_open pty_spawn" 4 re-add
    # (a program's own words of these names are no library's)
    in_reals@ strlist_len for i in
        in_reals@ i strlist_get file_read let a n err in
            err 0 == if a n re-own a n str_free end
        end
    end
end

# The words the text defines taken off the list.
[* | text:str] -> [*]
word re-own
    split_ws 0 let ws was in
        ws strlist_len for i in
            was if
                ws i strlist_get let name:str in
                    re_kinds@ name smap_contains? if re_kinds@ name smap_remove drop re_kinds! end
                end
            end
            ws i strlist_get is? ["word" | ":asm" | "extern"] was!
        end
        ws strlist_free
    end
end

# re_locals: the names let and for give in the file.
[*] -> [*]
word re-scan-locals
    64 smap_new re_locals!
    0 let naming in
        ntoks for i in
            i tok-code? not if continue end
            i "in" tok= if 0 naming! end
            naming if re_locals@ i tok-text ':' cut_char 2drop 1 smap_set re_locals! end
            i "let" tok= i "for" tok= or if 1 naming! end
        end
    end
end

# Tokens i to j, white space between them, written anew.
[*, i:int, j:int, text:str | what:str] -> [*]
word re-write
    let i j text:str what:str in i tok-off j tok-off j tok-len + i tok-off - text what edit end
end

# `dup 0 < if ret end` from token i on.
[* | i:int] -> [* | bool]
word re-handed?
    let i in
        i "dup" gv= i 1 + "0" gv= and i 2 + "<" gv= and i 3 + "if" gv= and i 4 + "ret" gv= and i 5 + "end" gv= and
        and-if i i 5 + gv-run-tight? end
    end
end

# The name err is used near token i, in the word it is in.
[* | i:int] -> [* | bool]
word re-err-used?
    let i in
        i while dup 0 > and-if dup "word" tok= not end do 1 - end
        begin
            1 +
            dup ntoks >= or-if dup "word" tok= end if break end
            dup "err" tok= if drop 1 ret end
        again
        drop 0
    end
end

# `let NAME in NAME 0 < if` from token i on (NAME may have a type): the place of NAME.
[* | i:int] -> [* | bool]
word re-let?
    let i in
        i 6 + ntoks < not if 0 ret end
        i "let" gv= i 2 + "in" gv= and i 4 + "0" gv= and i 5 + "<" gv= and i 6 + "if" gv= and not if 0 ret end
        i 1 + tok-text ':' cut_char 2drop let name:str in name i 3 + tok-text streq end
    end
end

# A call of one of the words at token i, and what is after it.
[*, i:int | kind:int] -> [*]
word re-call
    let i k in
        i 1 + let n in
            n "?ret" gv= n "ignore" gv= or if ret end
            n re-handed? if k 4 < k 3 != and if n n 5 + "?ret" "dup 0 < if ret end -> ?ret" re-write ret end end
            n "drop" gv= if
                k is? [1 | 3] if n n "ignore" "an error not looked at: ignore" re-write ret end
                k 2 == if n n "ignore drop" "an error not looked at: ignore" re-write ret end
            end
            k 1 == n "0" gv= and n 2 + "if" gv= and n n 2 + gv-run-tight? and if
                n 1 + "<" gv= if n n 2 + "if" "0 < if -> if" re-write ret end
                n 1 + ">=" gv= if n n 2 + "0 == if" "0 >= if -> 0 == if" re-write ret end
            end
            k 2 == n "0" gv= and n 2 + "if" gv= and n n 2 + gv-run-tight? and if
                n 1 + "<" gv= if n n 2 + "nip if" "0 < if -> nip if" re-write ret end
                n 1 + ">=" gv= if n n 2 + "nip 0 == if" "0 >= if -> nip 0 == if" re-write ret end
            end
            k 1 == n "0" gv= and n 1 + "==" gv= n 1 + "!=" gv= or and if ret end
            k 3 == if
                n "if" gv= if n n "0 == if" "if -> 0 == if" re-write ret end
                n "not" gv= n 1 + "if" gv= and n n 1 + gv-run-tight? and if n n 1 + "if" "not if -> if" re-write ret end
            end
            k is? [1 | 2] and-if n re-let? n 3 + n 6 + gv-run-tight? and end if
                k 1 == if
                    n 4 + n 6 + "if" "0 < if -> if" re-write ret
                elif n re-err-used? not if
                    n 2 + n 2 + "err in" "the error's name" re-write
                    n 3 + n 6 + "err if" "0 < if -> err if" re-write ret
                end
            end
            i tok-off
            64 strbuf_new "'" strbuf_append i tok-text strbuf_append k
            match
                [1] => "' leaves an error here (0: it went well), no number of bytes and no value" strbuf_append
                [3] => "' leaves an error on top here, where it left a flag: 0 is fine now" strbuf_append
                [_] => "' leaves an error on top of what it gives here: `?ret` hands it on, `let VALUE err in` has both" strbuf_append
            end
            strbuf_detach let t:str in t undecided t str_free end
        end
    end
end

# Token i is the type Errno, or ends with it (`err:Errno`, `Fd|Errno`).
[* | i:int] -> [* | bool]
word re-errno?
    tok-text let a n in
        a n "Errno" ends_with? and-if n 5 == or-if a n + 6 - u8@ is? ['|' | ':'] end end
    end
end

# The rule errors on the file being migrated.
[*] -> [*]
word errors-file
    gv-scan re-scan-locals
    ntoks for i in
        i tok-code? not if continue end
        i re-errno? if
            i tok-off i tok-len + 5 - 5 "Err" "Errno -> Err" edit continue
        end
        g_mac@ i da_get re_locals@ i tok-text smap_contains? or if continue end
        i 0 > and-if i 1 - is-definer? end if continue end
        re_kinds@ i tok-text smap_find let k there in there if i k re-call end end
    end
    re_locals@ smap_free g_ok@ smap_free g_bad@ smap_free g_mac@ da_free
end

# Token i makes what follows it a name.
[* | i:int] -> [* | bool]
word is-definer? tok-text is? ["word" | ":asm" | "extern" | "field" | "only" | "global" | "const"] end
