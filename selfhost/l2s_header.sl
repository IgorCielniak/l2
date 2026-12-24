# l2s's --emit-header: a library's C functions with C types, one for each
# word the program itself defines, and the header that declares them.  The
# types are the kinds of the words' effects (l2s_kinds.sl), the structs'
# fields those l2s_structs.sl keeps.
#
# A function is an id into hd-tab, 72 bytes each: its entry, its C name
# (address, length), its parameters (a list of 48 bytes each) and their
# count, the word's inputs and outputs (cells), its result (a parameter's
# record; 0: void) and its signature (0: none).
#
# A parameter: its name (address, length), its kind, how it is passed (0 its
# value, 1 the address an output goes to), its cell (an input's from the
# deepest, an output's likewise), and its place in a string (0 no string's,
# 1 the characters, 2 the length).

global opt-hdr          # --emit-header
global hd-file          # its FILE (0: beside the output)
global hd-filen
global hd-prefix        # --emit-header-prefix's
global hd-prefixn
global hd-tab
global hd-n
global hd-cap
global hd-kinds         # by kind: the entry of the first function that needs it (0: none)
global hd-done          # by kind: the struct is written
global hd-kn            # how many kinds that is for
global hd-names         # the C names taken (Text)
global hd-nn
global hd-nc
global hd-skips         # the words left out
global hd-sn
global hd-sc
global hd-lab           # the next of the functions' labels

# A parameter of a C function.
struct HdPar
    field name ptr
    field name_len int
    field kind int
    field out int           # it is the address of an output
    field cell int          # the input's or the output's number
    field part int          # of a string: 1 its address, 2 its length (else 0)
end

# A C function (hd-tab).
struct HdFn
    field entry Entry*
    field name ptr          # its C name
    field name_len int
    field pars HdPar*
    field count int         # the parameters
    field ins int           # the cells the word takes and leaves
    field outs int
    field result HdPar*     # what it returns (0: nothing)
    field sig Sig*          # (0: the word has none)
end

# A word left out, and why (hd-skips).
struct HdSkip
    field entry Entry*
    field why ptr
    field why_len int
end

#hd-set-prefix [*, addr:ptr | n:int] -> [*]
# --emit-header-prefix's P: what begins a C name.
word hd-set-prefix
    let a n in
        n 0 == if 1 else a c@ digit-value 10 < end
        n for i in a i + c@ c-ident-char? not or end
        if "--emit-header-prefix takes the start of a C name (letters, digits and _)" die-opt end
        hd-prefix a ! hd-prefixn n !
    end
end

#hd-check-options [*] -> [*]
# What --emit-header needs and does not go with.
word hd-check-options
    "--emit-header-prefix" given? opt-hdr @ not and if "--emit-header-prefix needs --emit-header" die-opt end
    opt-hdr @ not if ret end
    opt-cabi @ not if "--emit-header needs --c-abi (a library whose words C calls)" die-opt end
    mod-on @ if "--emit-header" "a module's words run on the stacks of the program that loads it" art-conflict end
    "--extern-runtime" given? if
        "--emit-header" "--extern-runtime" "its functions need stacks of the library's own" conflict
    end
    # (C calls the code: the stacks are recorded around the C calls it makes)
    c-cbs 1 !
end

# C's and C++'s own words, and the names the C library's headers declare: a
# function of such a name would take the place of the library's own in the
# program that loads this one.
word hd-c-names
    " alignas alignof and and_eq asm auto bitand bitor bool break case catch char class compl concept const consteval constexpr constinit const_cast continue co_await co_return co_yield decltype default delete do double dynamic_cast else enum explicit export extern false float for friend goto if inline int long mutable namespace new noexcept not not_eq nullptr operator or or_eq private protected public register reinterpret_cast requires restrict return short signed sizeof static static_assert static_cast struct switch template this thread_local throw true try typedef typeid typename typeof union unsigned using virtual void volatile wchar_t while xor xor_eq "
end

word hd-libc-names
    " NULL EOF FILE abort abs accept access acos acosh acosf aligned_alloc alarm alloca asctime asin asinf asinh asprintf assert at_quick_exit atan atan2 atan2f atanf atanh atexit atof atoi atol atoll basename bcmp bcopy bind bool brk bsearch btowc bzero cabs calloc cbrt ceil ceilf chdir chmod chown chroot clearenv clearerr clock clock_getres clock_gettime clock_nanosleep clock_settime close closedir confstr connect copysign cos cosf cosh creat ctime cuserid daemon difftime dirfd dirname div dladdr dlclose dlerror dlopen dlsym dprintf drand48 dup dup2 dup3 endpwent environ epoll_create epoll_create1 epoll_ctl epoll_wait erand48 erf erfc err errno errx eventfd execl execle execlp execv execve execvp exit exp exp2 expf explicit_bzero expm1 fabs fabsf faccessat fallocate fchdir fchmod fchown fclose fcntl fdatasync fdim fdopen feof ferror fflush ffs fgetc fgetpos fgets fileno flock floor floorf fma fmax fmin fmod fmodf fnmatch fopen fork fpathconf fprintf fputc fputs fread free freeaddrinfo freopen frexp fscanf fseek fseeko fsetpos fstat fstatat fsync ftell ftello ftruncate futimens fwrite getaddrinfo getauxval getc getchar getcwd getdelim getegid getenv geteuid getgid getgrgid getgrnam getgroups gethostbyname gethostname getitimer getline getlogin getnameinfo getopt getpagesize getpeername getpgid getpgrp getpid getppid getpriority getpwnam getpwuid getrandom getrlimit getrusage gets getsid getsockname getsockopt gettimeofday getuid getw getwchar glob globfree gmtime hypot iconv ilogb index inet_addr inet_ntoa inet_ntop inet_pton initgroups inotify_init int16_t int32_t int64_t int8_t intmax_t intptr_t ioctl isalnum isalpha isascii isatty isblank iscntrl isdigit isgraph isinf islower isnan isprint ispunct isspace isupper isxdigit j0 j1 jn jrand48 kill killpg labs lchown lcong48 ldexp ldiv lfind lgamma link linkat listen llabs lldiv llrint llround localeconv localtime lockf log log10 log1p log2 logb logf longjmp lrand48 lrint lround lsearch lseek lstat madvise main malloc max_align_t mblen mbstowcs mbtowc memccpy memchr memcmp memcpy memmem memmove mempcpy memrchr memset mincore mkdir mkdirat mkdtemp mkfifo mknod mkostemp mkstemp mktemp mktime mlock mlockall mmap modf mount mprotect mrand48 mremap msync munlock munmap nan nanosleep nearbyint nextafter nftw nice nrand48 ntohl ntohs htonl htons offsetof on_exit open openat opendir openlog pathconf pause pclose perror personality pipe pipe2 poll popen posix_fadvise posix_memalign posix_openpt posix_spawn pow powf ppoll prctl pread printf prlimit pselect ptrace ptrdiff_t ptsname putc putchar putenv puts putw pwrite qsort quick_exit raise rand rand_r random read readahead readdir readlink readlinkat readv realloc reallocarray realpath reboot recv recvfrom recvmsg regcomp regerror regexec regfree remainder remove remquo rename renameat rewind rewinddir rindex rint rmdir round sbrk scalb scalbn scandir scanf sched_yield seed48 seekdir select sem_close sem_open sem_post sem_wait send sendfile sendmsg sendto setbuf setegid setenv seteuid setgid setgroups sethostname setitimer setjmp setlocale setlogmask setpgid setpriority setregid setreuid setrlimit setsid setsockopt settimeofday setuid setvbuf shm_open shm_unlink shutdown sigaction sigaddset sigaltstack sigdelset sigemptyset sigfillset siglongjmp signal significand sigpending sigprocmask sigqueue sigsuspend sigwait sin sinf sinh size_t sleep snprintf socket socketpair splice sprintf sqrt sqrtf srand srand48 srandom sscanf ssize_t stat statfs statvfs stderr stdin stdout stime stpcpy stpncpy strcasecmp strcat strchr strcmp strcoll strcpy strcspn strdup strerror strfmon strftime strlcat strlcpy strlen strncasecmp strncat strncmp strncpy strndup strnlen strpbrk strptime strrchr strsep strsignal strspn strstr strtod strtof strtoimax strtok strtok_r strtol strtold strtoll strtoul strtoull strxfrm swab symlink sync syncfs sysconf sysinfo syscall syslog system tan tanf tanh tcgetattr tcsetattr tee telldir tempnam tgamma time timegm times tmpfile tmpnam toascii tolower toupper trunc truncate ttyname tzset uint16_t uint32_t uint64_t uint8_t uintmax_t uintptr_t ulimit umask umount uname ungetc unlink unlinkat unsetenv unshare usleep ustat utime utimes va_arg va_end va_list va_start valloc vasprintf vdprintf verr vfork vfprintf vfscanf vhangup vmsplice vprintf vscanf vsnprintf vsprintf vsscanf wait wait3 wait4 waitid waitpid warn warnx wcslen wcstombs wctomb write writev y0 y1 yn "
end

# The names of the assembly's own the program's words cannot have.
word hd-asm-names
    " _start dstack dstack_top dstack_guard rstack rstack_top rstack_guard list_capture_sp list_capture_stack l2_tls_on l2_c_stacks w_syscall "
end

#hd-listed? [*, addr:ptr, n:int, names:ptr | names_n:int] -> [* | flag:flag]
# The name is one of the list's (each between spaces).
word hd-listed?
    ct-tb-n @
    let a n la ln s in
        ' ' tb-byte a n tb-append ' ' tb-byte
        la ln ct-tb s + ct-tb-n @ s - has-text?
        ct-tb-n s !
    end
end

# ---- C names

#hd-asm-name? [*, addr:ptr | n:int] -> [* | flag:flag]
# The assembly has a label of that name, or may.
word hd-asm-name?
    let a n in
        a n hd-asm-names hd-listed?
        n 2 > if a 2 "w_" s= a 3 "wr_" s= or a 3 "l2_" s= or a 3 "l2c" s= or else 0 end or
    end
end

#hd-cname [*, addr:ptr | n:int] -> [*, addr':ptr | n':int]
# The name as C takes it, after the prefix.
word hd-cname
    c-abi-name
    hd-prefixn @ 0 == if ret end
    let a n in
        pool-free @
        hd-prefix @ hd-prefixn @ pool-append a n pool-append
        pool-free @ over -
    end
end

#hd-taken? [*, addr:ptr | n:int] -> [* | flag:flag]
word hd-taken?
    let a n in
        hd-nn @ for i in hd-names @ i Text.[] dup Text.at@ swap Text.len@ a n s= if 1 ret end end
        0
    end
end

#hd-take [*, addr:ptr | n:int] -> [*]
word hd-take
    hd-names hd-nn hd-nc Text.size sr-room
    hd-names @ hd-nn @ Text.[]
    let a n r:Text in a r.at! n r.len! end
    hd-nn hd-nn @ 1 + !
end

#hd-kind-name [* | kind:int] -> [*, addr:ptr | n:int]
# The C name of a kind the header declares.
word hd-kind-name kd-name fx-source-name hd-cname end

#hd-param-name [*, addr:ptr, n:int, pars | k:int] -> [*, addr':ptr | n':int]
# The name of a parameter as C takes it, none of the k before it having it,
# nor a type.
word hd-param-name
    let a n pars k in
        n 0 == if "x" n! a! end
        a n c-abi-name n! a!
        begin
            a n hd-c-names hd-listed? a n hd-taken? or
            k for i in pars i HdPar.[] dup HdPar.name@ swap HdPar.name_len@ a n s= or end
            not if a n ret end
            pool-free @
            a n pool-append '_' pool-byte
            a!
            n 1 + n!
        again
    end
end

# ---- What a word's effect says

#hd-real [* | kind:int] -> [* | kind':int]
# The kind another name stands for.
word hd-real while dup kd-form 9 == do kd-base end end

#hd-root [* | kind:int] -> [* | kind':int]
# What the kind is made over in the end.
word hd-root while dup kd-form dup 9 == swap 4 == or do kd-base end end

#hd-class [* | par:HdPar] -> [* | class:int]
# How C holds the value: 0 a register of 8 bytes, 1 a double, 2 an int that
# is a flag, 3 a byte.
word hd-class
    dup HdPar.part@ if drop 0 ret end
    HdPar.kind@ hd-root
    match [4] => 1 [3] => 2 [5] => 3 [_] => 0 end
end

#hd-par [*, pars:HdPar, k:int, name:ptr, name_n:int, kind:int, out:int, cell:int | part:int] -> [* | par:HdPar]
# The k-th parameter's record.
word hd-par
    let pars k a n kind out cell part in
        pars k HdPar.[]
        let p:HdPar in
            a p.name! n p.name_len! kind hd-real p.kind! out p.out! cell p.cell! part p.part!
            p
        end
    end
end

#hd-cell [*, sig | i:int] -> [*, addr:ptr, n:int | cell:int]
# The name and the kind of the signature's cell (0: the word has none).
word hd-cell
    let s i in
        s 0 == if 0 0 0 ret end
        s i kf-cell
        let c:SigCell in
            c kf-name
            c.kind@ 0 == if c.like@ dup 0 >= if s swap kf-cell SigCell.kind@ else drop 0 end else c.kind@ end
        end
    end
end

#hd-named [*, addr:ptr, n:int, cell:int, par, pars:HdPar | k:int] -> [*, addr':ptr | n':int]
# The name a parameter gets: the item's, a string's length NAME_len, the
# other cells of a tuple NAME_2 and so on, xK without one.
word hd-named
    let a n c i pars k in
        ct-tb-n @
        let s in
            n if a n tb-append else 'x' tb-byte i 1 + tb-dec end
            c kc-id kd-form 6 == if
                c 16 shr 0xff band
                let part in
                    c kc-id K-STR == if part if "_len" tb-append end
                    elif part if '_' tb-byte part 1 + tb-dec end
                end
            end
            s tb-take str-text pars k hd-param-name
        end
    end
end

#hd-part [* | cell:int] -> [*, kind:int | string:int]
# The kind of the cell taken alone, and its place in a string.
word hd-part
    dup kc-id hd-real swap 16 shr 0xff band
    let k part in
        k K-STR == if part if K-INT 2 else K-PTR 1 end ret end
        k kd-form 6 == if k kd-parts part 8 * + @ 0 ret end
        k 0
    end
end

#hd-fn [* | i:int] -> [* | function:HdFn]
inline word hd-fn hd-tab @ swap HdFn.[] end

#hd-single? [*, sig | i:int] -> [* | flag:flag]
# The cell is no tuple's.
word hd-single? dup 0 < if 2drop 0 ret end hd-cell nip nip kc-id hd-real kd-form 6 != end

#hd-pars [* | function:HdFn] -> [*]
# Its parameters: the inputs, then the outputs but the top one, which is
# the result (unless it is a part of a tuple).
word hd-pars
    let f:HdFn in
        f.ins@ f.outs@ f.sig@ 0
        let nin nout s k in
            nin nout + 1 + HdPar.size * halloc
            nout if s nin nout + 1 - hd-single? else 0 end
            let pars res in
                nin nout + res - for i in
                    s i hd-cell
                    let a n c in
                        a n c i pars k hd-named c hd-part
                        let pa pn kind st in
                            pars k pa pn kind i nin >= if 1 i nin - else 0 i end st hd-par drop
                        end
                    end
                    k 1 + k!
                end
                pars f.pars! k f.count!
                res if
                    pars k "" s nin nout + 1 - hd-cell nip nip kc-id 0 nout 1 - 0 hd-par
                else 0 end
                f.result!
            end
        end
    end
end

#hd-need [*, kind:int | entry:Entry] -> [*]
# The header declares the kind, and those it is made of.
word hd-need
    let k e in
        k hd-real k!
        k K-STR <= if ret end
        k 8 * hd-kinds @ + dup @ if drop ret end e !
        k kd-form
        match
            [4] => k kd-base e hd-need
            [6] => k kd-cells for i in k kd-parts i 8 * + @ e hd-need end
            [5] =>
                k hd-struct
                let s in
                    s if
                        s StructRec.count@ for i in
                            s StructRec.first@ i + sf-ent
                            let f in
                                f hd-inner dup if 1 - hd-sr-kind else drop f sf-kind end
                                dup 0 >= if e hd-need else drop end
                            end
                        end
                    end
                end
            [_] =>
        end
    end
end

#hd-sr-kind [* | struct] -> [* | kind:int]
# The kind of the struct's name (-1: none).
word hd-sr-kind sr-ent dup StructRec.name@ swap StructRec.name_len@ kd-find end

#hd-struct [* | kind:int] -> [* | struct:StructRec]
# The record of the struct the kind points to (0: it is a variant, whose
# fields C does not see, or one of a C header).
word hd-struct
    kd-ent Kind.struct@ dup if 1 - sr-ent dup hd-c-struct? over hd-opaque? or if drop 0 end end
end

#hd-opaque? [* | struct:StructRec] -> [* | flag:flag]
# Compile-time code laid it out (a variant): its fields may share their place.
word hd-opaque? StructRec.form@ 3 == end

#hd-inner [* | field:FieldRec] -> [* | struct]
# The struct the field holds (an id + 1; 0: it holds none, or one whose
# fields C does not see: it is bytes there).
word hd-inner FieldRec.struct@ dup if dup 1 - sr-ent hd-opaque? if drop 0 end end end

#hd-c-struct? [* | struct:StructRec] -> [* | flag:flag]
# The struct is a C header's: the program that includes it has it from there.
word hd-c-struct?
    StructRec.file@ dup if
        File.path@ dup strlen
        let a n in n 2 > if a n + 2 - 2 ".h" s= else 0 end end
    end
end

#hd-from-c? [* | kind:int] -> [* | flag:flag]
# The kind is a struct or an enum of a C header.
word hd-from-c?
    let k in
        k kd-form 7 == if k kd-parts 1 == ret end
        k kd-form 5 == if k kd-ent Kind.struct@ dup if 1 - sr-ent hd-c-struct? end ret end
        0
    end
end

# ---- C types

#hd-type [* | kind:int] -> [*]
# The kind's C type written, and a space unless it ends in a `*`.
word hd-type
    hd-real
    let k in
        k
        match
            [0] => "int64_t " type
            [1] => "int64_t " type
            [2] => "void *" type
            [3] => "int " type
            [4] => "double " type
            [5] => "uint8_t " type
            [_] =>
                k hd-from-c? if
                    k kd-form 5 == if "void *" else "int64_t " end type
                else
                    k hd-kind-name type
                    k kd-form 5 == if " *" else " " end type
                end
        end
    end
end

#hd-par-type [*, par:HdPar | out:flag] -> [*]
# The parameter's type (out: the address of one).
word hd-par-type
    let p:HdPar out in
        p.part@
        match
            [1] => "const char *" type
            [2] => "size_t " type
            [_] => p.kind@ hd-type
        end
        out if "*" type end
    end
end

#hd-prototype [* | function:HdFn] -> [*]
word hd-prototype
    let f:HdFn in
        f.result@ dup if 0 hd-par-type else drop "void " type end
        f.name@ f.name_len@ type "(" type
        f.count@ for i in
            i if ", " type end
            f.pars@ i HdPar.[]
            let p:HdPar in p p.out@ hd-par-type p.name@ p.name_len@ type end
        end
        f.count@ 0 == if "void" type end
        ");" say
    end
end

# ---- Structs

#hd-field-size [* | access] -> [* | bytes:int]
# The size and the alignment of a field C reads as a number (0: it does not).
word hd-field-size
    match [1] => 8 [2] => 1 [3] => 1 [4] => 2 [5] => 2 [6] => 4 [7] => 4 [8] => 4 [_] => 0 end
end

#hd-fits? [* | field:FieldRec] -> [* | flag:flag]
# The field's elements are of the size C's type for it has (else they are
# bytes).
word hd-fits?
    let f:FieldRec in
        f hd-inner if 1 else f.access@ hd-field-size dup 0 != swap f.bytes@ == and end
    end
end

#hd-align [* | struct:StructRec] -> [* | bytes:int]
# The alignment C gives it (1: it is packed).
word hd-align
    let s:StructRec in
        s hd-natural? not if 1 ret end
        1
        s.count@ for i in s.first@ i + sf-ent hd-field-align max end
    end
end

#hd-field-align [* | field:FieldRec] -> [* | bytes:int]
word hd-field-align
    let f:FieldRec in
        f hd-inner dup if 1 - sr-ent hd-align
        else drop f hd-fits? if f.bytes@ else 1 end end
    end
end

#hd-natural? [* | struct:StructRec] -> [* | flag:flag]
# C lays the fields out where L2 does.
word hd-natural?
    0 1 0
    let s:StructRec at al big in
        s.count@ for i in
            s.first@ i + sf-ent
            let f:FieldRec in
                f hd-field-align
                let a in
                    a al max al!
                    s.form@ 2 == if 0 else at a + 1 - a / a * end
                    f.off@ != if 0 ret end
                    f.off@ f sf-size + at!
                    at big max big!
                end
            end
        end
        big al + 1 - al / al * s.bytes@ ==
    end
end

#hd-field-type [* | field:FieldRec] -> [*]
# The C type of one element of the field.
word hd-field-type
    let f:FieldRec in
        f hd-inner if f hd-inner 1 - hd-sr-kind hd-kind-name type " " type ret end
        f hd-fits? not if "unsigned char " type ret end
        f sf-kind hd-real f.type@ f.type_len@
        let k a n in
            f.access@
            match
                [1] =>
                    k K-PTR == k K-FLOAT == or k K-STR > or if k hd-type
                    elif a n "u64" s= a n "uint64_t" s= or a n "size_t" s= or a n "unsigned long" s= or if "uint64_t " type
                    else "int64_t " type end
                [2] => "uint8_t " type
                [3] => a n "char" s= if "char " else "int8_t " end type
                [4] => "uint16_t " type
                [5] => "int16_t " type
                [6] => "uint32_t " type
                [7] => "int32_t " type
                [_] => "float " type
            end
        end
    end
end

#hd-pad [*, bytes:int | k:int] -> [*]
# Bytes no field has.
word hd-pad
    let n k in "    unsigned char _pad" type k put-dec "[" type n put-dec "];" say end
end

#hd-field [* | field:FieldRec] -> [*]
word hd-field
    let f:FieldRec in
        "    " type f hd-field-type
        f.name@ f.name_len@ c-abi-name 2dup type hd-c-names hd-listed? if "_" type end
        f.count@
        let count in
            f hd-inner 0 == if f hd-fits? not else 0 end if
                # (bytes, all its elements')
                "[" type f sf-size put-dec "]" type
            elif count 0 >= if "[" type count put-dec "]" type end
        end
        ";" say
    end
end

#hd-struct-body [*, kind:int | struct:StructRec] -> [*]
# The struct written, after those it holds.
word hd-struct-body
    let k s:StructRec in
        k 8 * hd-done @ + dup @ if drop ret end 1 !
        s.count@ for i in
            s.first@ i + sf-ent hd-inner dup if
                1 - dup hd-sr-kind swap sr-ent hd-struct-body
            else drop end
        end
        s hd-natural? s.form@ 2 == 0 0
        let natural union at pads in
            union if "union " else "struct " end type k hd-kind-name type " {" say
            s.count@ for i in
                s.first@ i + sf-ent
                let f:FieldRec in
                    natural union or not if
                        f.off@ at > if f.off@ at - pads hd-pad pads 1 + pads! end
                    end
                    f hd-field
                    f.off@ f sf-size + at max at!
                end
            end
            natural not s.bytes@ at > and if
                s.bytes@ union if 0 else at end - pads hd-pad
            end
            natural if "};" else "} __attribute__((packed));" end say
            "" say
        end
    end
end

# ---- Enums and bits

#hd-dec [* | n:int] -> [*]
word hd-dec dup 0 < if "-" type neg end put-dec end

#hd-member [*, entry:Entry | kind:int] -> [*, addr:ptr | n:int]
# The rest of the const's name after the kind's and a `.` (0 0: the const
# is none of its).
word hd-member
    let e:Entry k in
        e.kind@ 1 != e.seen@ 0 == or if 0 0 ret end
        e.name@ e.name_len@ k kd-name
        let a n ka kn in
            n kn 1 + > if a kn ka kn s= a kn + c@ '.' == and else 0 end if
                a kn + 1 + n kn - 1 -
                2dup "." has-text? if 2drop 0 0 end
            else 0 0 end
        end
    end
end

#hd-const-value [* | entry:Entry] -> [*, value | flag:flag]
# A const's value, when it is an integer.
word hd-const-value
    tok @ tok-len @ tok-line @
    let e:Entry t n l in
        tok e.body@ ! tok-len e.body_n@ !
        parse-number
        tok t ! tok-len n ! tok-line l !
    end
end

#hd-members [* | kind:int] -> [*]
# Its names as C constants: an enum's, those an int does not hold as macros.
word hd-members
    0
    let k open in
        2 for wide in
            nwords @ for i in
                dict i Entry.[]
                let e in
                    e k hd-member
                    let a n in
                        n if
                            e hd-const-value
                            let v ok in
                                v 0x7fffffff > v 0 0x7fffffff - < or
                                let big in
                                    ok if big wide == else 0 end if
                                        wide if
                                            "#define " type k a n hd-member-name type " ((int64_t)" type
                                            v 0x8000000000000000 == if "-9223372036854775807 - 1" type else v hd-dec end
                                            ")" say
                                        else
                                            open if "," say else "enum {" say 1 open! end
                                            "    " type k a n hd-member-name type " = " type v hd-dec
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            wide not open and if nl "};" say end
        end
    end
end

#hd-member-name [*, kind:int, addr:ptr | n:int] -> [*, addr':ptr | n':int]
# KIND_NAME.
word hd-member-name
    c-abi-name rot hd-kind-name
    let a n ka kn in
        pool-free @
        ka kn pool-append '_' pool-byte a n pool-append
        pool-free @ over -
    end
end

# ---- The words the header has

#hd-error [*, entry, code:ptr, code_n:int, message:ptr | message_n:int] -> [*]
# An error at the definition.
word hd-error
    let e ca cn ma mn in
        e lw-rec
        let r:Def in
            "error" ca cn ma mn r.file@ file-abs-path str-text r.line@ r lw-col 4 dg-render
        end
        dg-errs dg-errs @ 1 + !
    end
end

#hd-skip [*, entry:Entry, why:ptr | why_n:int] -> [*]
# The word is left out of the header, which says why.
word hd-skip
    hd-skips hd-sn hd-sc HdSkip.size sr-room
    hd-skips @ hd-sn @ HdSkip.[]
    let e a n r:HdSkip in e r.entry! a r.why! n r.why_len! end
    hd-sn hd-sn @ 1 + !
end

#hd-own? [* | entry:Entry] -> [* | flag:flag]
# A word of the program's own that a call of its name reaches: not made by a
# struct, nor private to its file, nor compile-time code.
word hd-own?
    let e:Entry in
        e.kind@ dup 0 == swap 2 == or not if 0 ret end
        e.seen@ 0 == e.before@ 0 != or e.flags@ 69 band 0 != or if 0 ret end
        e extern? if 0 ret end
        e lw-rec Def.file@ own-file? not if 0 ret end
        e.name@ e.name_len@ ":" has-text? not e hd-written? and
    end
end

#hd-written? [* | entry:Entry] -> [* | flag:flag]
# The source itself has the definition: its name after the keyword, not a
# text that defines it for the source (a global's, an enum's words).
word hd-written?
    let e:Entry in
        e lw-rec dup Def.file@ swap Def.shown@
        let f p in
            p 0 == if 0 ret end
            p addr-file f != if 0 ret end
            while p c@ c-space? not if p c@ 0 != else 0 end do p 1 + p! end
            while p c@ c-space? do p 1 + p! end
            p e.name_len@ e.name@ e.name_len@ s= p e.name_len@ + c@ c-space? and
        end
    end
end

#hd-cells [* | entry:Entry] -> [*, sig, nin:int, nout:int | ok:flag]
# The cells the word takes and leaves, from its effect comment, else from its
# code; not ok: hd-skip has why.
word hd-cells
    dup fx-found
    let e k left in
        e fx-read
        fx-rok @ if fx-rin @ 0 != fx-rout @ 0 != or fx-rbt @ or fx-rq @ or fx-rkn @ not or else 0 end if
            e "it moves cells of the caller's return stack" hd-skip 0 0 0 0 ret
        end
        fx-ok @ if
            fx-in @ 0 < fx-out @ 0 < or if
                e "it takes or leaves a number of cells that varies" hd-skip 0 0 0 0 ret
            end
            fx-in @ fx-out @
            let nin nout in
                k 0 >= if k nin > left 0 >= if left k - nout nin - != else 0 end or else 0 end if
                    ct-tb-n @
                    let s in
                        "'" tb-append e Entry.name@ e Entry.name_len@ tb-append "' takes " tb-append k tb-dec
                        " and leaves " tb-append left 0 max tb-dec " (cells), its effect comment says " tb-append
                        nin tb-dec " and " tb-append nout tb-dec
                        e "c-header-effect" s tb-take str-text hd-error
                    end
                end
                e hd-kind-misfit
                e kf-build nin nout 1
            end
        else
            k 0 < if e "its effect is not known" hd-skip 0 0 0 0 ret end
            0 k left 0 max 1
        end
    end
end

#hd-kind-misfit [* | entry:Entry] -> [*]
# An error when the word leaves a cell of another kind than its effect says.
word hd-kind-misfit
    let e in
        kw-wn @ for i in
            kw-w @ i KindWarning.[]
            let w:KindWarning in
                w.entry@ e == w.what@ 11 == and if
                    ct-tb-n @
                    let s in
                        w kw-tb-message
                        e "c-header-effect" s tb-take str-text hd-error ret
                    end
                end
            end
        end
    end
end

#hd-c-fail [*, entry:Entry, addr:ptr | n:int] -> [*]
# The error of a name C has already.
word hd-c-fail
    ct-tb-n @
    let e a n s in
        "'" tb-append a n tb-append a n hd-asm-name? if "' is the assembly's" else "' is C's" end tb-append
        ": rename it, or give --emit-header-prefix P" tb-append
        e "c-header-name" s tb-take str-text hd-error
    end
end

#hd-c-name? [*, addr:ptr | n:int] -> [* | flag:flag]
# C has the name, or the assembly, or a C function the program calls.
word hd-c-name?
    let a n in
        a n hd-c-names hd-listed? a n hd-libc-names hd-listed? or a n hd-asm-name? or if 1 ret end
        nwords @ for i in
            dict i Entry.[]
            let e:Entry in e.kind@ 7 == if e.name@ e.name_len@ a n s= if 1 ret end end end
        end
        0
    end
end

#hd-name-types [*] -> [*]
# The names of the kinds declared, taken first.
word hd-name-types
    hd-kn @ for k in
        k 8 * hd-kinds @ + @
        let e in
            e if k hd-from-c? k kd-form 6 == or not else 0 end if
                k hd-kind-name
                let a n in
                    a n hd-c-names hd-listed? a n hd-libc-names hd-listed? or a n hd-taken? or if e a n hd-c-fail end
                    a n hd-take
                end
            end
        end
    end
end

#hd-name-words [*] -> [*]
# Each function's C name: two words with one have their bytes in hex after it.
word hd-name-words
    hd-n @ for i in
        i hd-fn let f:HdFn in f.entry@ dup Entry.name@ swap Entry.name_len@ hd-cname f.name_len! f.name! end
    end
    hd-n @ halloc
    let twice in
        hd-n @ for i in
            i hd-fn dup HdFn.name@ swap HdFn.name_len@ 0
            let a n same in
                hd-n @ for j in j hd-fn dup HdFn.name@ swap HdFn.name_len@ a n s= same + same! end
                twice i + same 1 > a n hd-taken? or c!
            end
        end
        hd-n @ for i in i hd-fn twice i + c@ hd-name-word end
        twice hfree
    end
end

#hd-name-word [*, function:HdFn | twice:flag] -> [*]
word hd-name-word
    let f:HdFn twice in
        f.name@ f.name_len@
        let a n in
            twice if
                pool-free @
                a n pool-append "__" pool-append
                a!
                f.entry@ dup Entry.name@ swap Entry.name_len@
                let wa wn in
                    wn for j in wa j + c@ dup 4 shr hex_char pool-byte 15 band hex_char pool-byte end
                end
                while a pool-free @ over - hd-taken? do '_' pool-byte end
                pool-free @ a - n!
            end
            a n hd-c-name? if f.entry@ a n hd-c-fail end
            a n hd-take
            a f.name! n f.name_len!
        end
    end
end

#hd-plan [*] -> [*]
# --emit-header: the functions, once the program is read and checked.
word hd-plan
    opt-hdr @ not if ret end
    kd-init
    hd-kn kd-n @ !
    hd-kinds hd-kn @ 8 * halloc ! hd-kinds @ hd-kn @ 8 * 0 fill-bytes
    hd-done hd-kn @ 8 * halloc ! hd-done @ hd-kn @ 8 * 0 fill-bytes
    nwords @ for i in
        dict i Entry.[]
        let e:Entry in
            e hd-own? if
                e.name@ e.name_len@ "main" s= if
                    e "a program's start" hd-skip
                else
                    e hd-cells
                    let s nin nout ok in
                        ok if
                            hd-tab hd-n hd-cap HdFn.size sr-room
                            hd-n @ hd-fn
                            let f:HdFn in
                                e f.entry! 0 f.count! nin f.ins! nout f.outs! s f.sig!
                            end
                            hd-n hd-n @ 1 + !
                            s if nin nout + for j in s j hd-cell nip nip kc-id e hd-need end end
                            # (its code, also when nothing calls it or all calls copy it)
                            e.flags@ 512 bor e.flags!
                        end
                    end
                end
            end
        end
    end
    hd-name-types
    hd-n @ for i in i hd-fn hd-pars end
    hd-name-words
end

# ---- The header

#hd-types [*] -> [*]
# The kinds the functions need: the structs' names, the kinds over others,
# then the structs' fields.
word hd-types
    0
    let any in
        hd-kn @ for k in
            k 8 * hd-kinds @ + @ if k hd-from-c? not else 0 end if
                k kd-form
                match
                    [5] =>
                        k hd-struct dup if StructRec.form@ 2 == end if "typedef union " else "typedef struct " end type
                        k hd-kind-name 2dup type " " type type ";" say 1 any!
                    [_] =>
                end
            end
        end
        hd-kn @ for k in
            k 8 * hd-kinds @ + @ if k hd-from-c? not else 0 end if
                k kd-form
                match
                    [4] => "typedef " type k kd-base hd-type k hd-kind-name type ";" say 1 any!
                    [7] => "typedef int64_t " type k hd-kind-name type ";" say k hd-members 1 any!
                    [8] => "typedef int64_t " type k hd-kind-name type ";" say k hd-members 1 any!
                    [_] =>
                end
            end
        end
        any if "" say end
    end
    hd-kn @ for k in
        k 8 * hd-kinds @ + @ if k hd-from-c? not k kd-form 5 == and else 0 end if
            k hd-struct dup if k swap hd-struct-body else drop end
        end
    end
end

#hd-write [*] -> [*]
# The header, in FILE or beside the output.
word hd-write
    hd-file @ dup 0 == if drop c-header-path end
    let path in
        path c-header-begin
        let mark in
            hd-types
            hd-n @ for i in i hd-fn hd-prototype end
            hd-sn @ if
                hd-n @ if "" say end
                hd-sn @ for i in
                    hd-skips @ i HdSkip.[]
                    let r:HdSkip in
                        "/* " type r.entry@ dup Entry.name@ swap Entry.name_len@ hd-comment ": " type r.why@ r.why_len@ type " */" say
                    end
                end
            end
            path mark c-header-end
        end
    end
end

#hd-comment [*, addr:ptr | n:int] -> [*]
# A word's name in a comment, which a `*/` in it does not end.
word hd-comment
    let a n in
        n for i in
            a i + c@
            dup '/' == i 0 > and if a i + 1 - c@ '*' == if ' ' emit end end
            emit
        end
    end
end

# ---- The functions

#hd-slot [* | k:int] -> [*]
# The k-th cell of the wrapper's frame under the registers it keeps.
word hd-slot "[rbp - " type 8 * 48 + put-dec "]" type end

#hd-put-function [* | function:HdFn] -> [*]
# NAME: the arguments in cells of the stacks l2_ch_enter gives, the word
# called, its outputs read.
word hd-put-function
    0 0 0 0
    let f:HdFn ints xmms stack outs in
        "global " type f.name@ f.name_len@ type ":function" say
        "$" type f.name@ f.name_len@ type ":" say
        "    push rbp\n    mov rbp, rsp\n    push rbx\n    push r12\n    push r13\n    push r14\n    push r15" say
        f.count@ f.ins@ - 4 + 1 bor 8 *
        let frame in
            "    sub rsp, " type frame put-dec nl
            "    call l2_ch_enter" say
            "    mov " type 0 hd-slot ", r14\n    mov " type 1 hd-slot ", r15\n    mov " type 2 hd-slot
            ", rbx\n    mov " type 3 hd-slot ", rax" say
            f.ins@ if "    sub r12, " type f.ins@ 8 * put-dec nl end
            f.count@ for i in
                f.pars@ i HdPar.[]
                let p:HdPar in
                    p.out@ if 0 else p hd-class end
                    let class in
                        class 1 == if
                            xmms 8 < if
                                "    movsd " type f p hd-in-cell ", xmm" type xmms put-dec nl
                                xmms 1 + xmms!
                            else
                                "    mov rax, " type stack hd-stack-arg nl stack 1 + stack!
                                "    mov " type f p hd-in-cell ", rax" say
                            end
                        else
                            # (in rax when it is on the stack or narrow)
                            ints 6 >= class 0 != or
                            let moved in
                                moved if
                                    "    mov rax, " type
                                    ints 6 < if ints put-int-reg else stack hd-stack-arg stack 1 + stack! end
                                    nl
                                end
                                class 2 == if "    movsxd rax, eax" say end
                                class 3 == if "    movzx eax, al" say end
                                "    mov " type
                                p.out@ if outs 4 + hd-slot outs 1 + outs! else f p hd-in-cell end
                                ", " type moved if "rax" type else ints put-int-reg end nl
                                ints 1 + 6 min ints!
                            end
                        end
                    end
                end
            end
            "    call " type f.entry@ label-text type nl
            # (rsp is as it was: the frame by it, as the word may use rbp)
            "    lea rbp, [rsp + " type frame 40 + put-dec "]" say
        end
        "    mov rbx, " type 2 hd-slot "\n    mov rax, " type 0 hd-slot "\n    mov [rbx], rax\n    mov rax, " type
        1 hd-slot "\n    mov [rbx + 8], rax" say
        0 outs!
        f.count@ for i in
            f.pars@ i HdPar.[]
            let p:HdPar in
                p.out@ if
                    "    mov r10, " type outs 4 + hd-slot nl
                    "    test r10, r10\n    jz ..@l2h" type hd-lab @ put-dec nl
                    "    mov rax, " type f p hd-out-cell nl
                    p hd-class
                    match
                        [2] => "    xor ecx, ecx\n    test rax, rax\n    setne cl\n    mov [r10], ecx" say
                        [3] => "    mov [r10], al" say
                        [_] => "    mov [r10], rax" say
                    end
                    "..@l2h" type hd-lab @ put-dec ":" say
                    hd-lab hd-lab @ 1 + !
                    outs 1 + outs!
                end
            end
        end
        f.result@
        let p:HdPar in
            p if
                p hd-class
                match
                    [1] => "    movsd xmm0, [r12]" say
                    [2] => "    xor eax, eax\n    cmp qword [r12], 0\n    setne al" say
                    [3] => "    movzx eax, byte [r12]" say
                    [_] => "    mov rax, [r12]" say
                end
            end
        end
        "    cmp qword " type 3 hd-slot ", 0\n    je ..@l2h" type hd-lab @ put-dec nl
        "    mov r10, " type 3 hd-slot "\n    call l2_ch_leave" say
        "..@l2h" type hd-lab @ put-dec ":" say
        hd-lab hd-lab @ 1 + !
        "    lea rsp, [rbp - 40]\n    pop r15\n    pop r14\n    pop r13\n    pop r12\n    pop rbx\n    pop rbp\n    ret" say
        "" say
    end
end

#hd-stack-arg [* | k:int] -> [*]
# The k-th argument on the C stack.
word hd-stack-arg "[rbp + " type 8 * 16 + put-dec "]" type end

#hd-in-cell [*, function:HdFn | par:HdPar] -> [*]
# The cell an input goes to.
word hd-in-cell HdPar.cell@ swap HdFn.ins@ 1 - swap - put-cell end

#hd-out-cell [*, function:HdFn | par:HdPar] -> [*]
# The cell an output is in.
word hd-out-cell HdPar.cell@ swap HdFn.outs@ 1 - swap - put-cell end

#hd-put-functions [*] -> [*]
word hd-put-functions
    "" say
    "; -----------------------------------------------------------------------------" say
    "; The C functions of --emit-header" say
    "; -----------------------------------------------------------------------------" say
    hd-n @ for i in i hd-fn hd-put-function end
    hd-n @ if hd-put-enter hd-put-leave end
end

# A C function's code runs its word on the stacks of the thread that calls it.
# A thread's first call maps them, with the header the code finds its state by
# (core.sl's TLS_HDR_ cells; also the next header at 72, at 80 the address of
# l2_ch_state, which tells this library's headers from another L2 library's
# or an L2 program's, and at 88 the GS base another had set: the threads an
# L2 program starts have one thread pointer), and makes the header the
# thread's GS base, as a callback does on a thread the program did not start
# (put-cb-attach).  They are kept, and are those of the next thread with the
# same thread pointer.  A call from C code the library itself called goes on from where
# its stacks were (the record the header names, as for a callback).  GS is
# given back when it was another's.
#
# l2_ch_state: 0 nothing done yet, 1 being done, 2 GS is read and set by
# rdgsbase and wrgsbase, 3 by arch_prctl (the kernel does not allow those),
# 4 there is no thread pointer (no C library): one thread, on the library's
# own stacks.

#hd-put-enter [*] -> [*]
# l2_ch_enter: r12, r13 the stacks, rbx the record, r14, r15 what it held,
# rax the GS base l2_ch_leave gives back (0: none); it keeps the registers of
# the arguments.
word hd-put-enter
    "l2_ch_enter:
    mov eax, [rel l2_ch_state]
    cmp eax, 2
    jne .slow
    db 0xf3, 0x48, 0x0f, 0xae, 0xc8
.gs:
    test rax, rax
    jz .other
    mov r10, [rax + 64]
    cmp r10, [fs:0]
    jne .other
    lea r10, [rel l2_ch_state]
    cmp [rax + 80], r10
    jne .other
    mov rbx, [rax + 40]
    xor eax, eax
.record:
    mov r14, [rbx]
    mov r15, [rbx + 8]
    test r14, r14
    jz .within
    mov r12, r14
    mov r13, r15
    mov qword [rbx], 0
.within:
    sub r12, 512
    sub r13, 512
    ret
.other:
    mov r14, rax
    test r14, r14
    jz .key
    lea r10, [rel l2_ch_state]
    cmp [r14 + 80], r10
    jne .key
    xor r14d, r14d
.key:
    mov r10, [fs:0]
    mov rbx, [rel l2_ch_threads]
.find:
    test rbx, rbx
    jz .map
    cmp [rbx + 64], r10
    jne .next
    cmp [rbx + 88], r14
    je .found
.next:
    mov rbx, [rbx + 72]
    jmp .find
.found:
    cmp qword [rbx + 48], 0
    jne .set
    mov rax, [rbx + 24]
    mov [rbx + 48], rax
    mov rax, [rbx + 32]
    mov [rbx + 56], rax
.set:
    cmp dword [rel l2_ch_state], 2
    jne .set_slow
    db 0xf3, 0x48, 0x0f, 0xae, 0xdb
.old:
    mov rax, r14
    mov rbx, [rbx + 40]
    jmp .record
.set_slow:" say
    hd-push
    "    mov edi, 0x1001
    mov rsi, rbx
    mov eax, 158
    syscall" say
    hd-pop
    "    jmp .old
.map:" say
    hd-push
    81920 opt-rsz @ dup 0 == if drop 65536 end 63 + -64 band + dup opt-dsz @ dup 0 == if drop 65536 end 63 + -64 band +
    let rtop dtop in
        "    xor edi, edi\n    mov esi, " type dtop 64 + put-dec nl
        "    mov edx, 3
    mov r10d, 34
    mov r8, -1
    xor r9d, r9d
    mov eax, 9
    syscall
    cmp rax, -4096
    ja .nomem
    mov rbx, rax
    mov [rbx], rbx
    lea rcx, [rbx + 128]
    mov [rbx + 8], rcx
    lea rcx, [rbx + 69632]
    mov [rbx + 16], rcx" say
        "    lea rcx, [rbx + " type dtop put-dec "]
    mov [rbx + 24], rcx
    mov [rbx + 48], rcx" say
        "    lea rcx, [rbx + " type rtop put-dec "]
    mov [rbx + 32], rcx
    mov [rbx + 56], rcx
    lea rcx, [rbx + 48]
    mov [rbx + 40], rcx
    mov rcx, [fs:0]
    mov [rbx + 64], rcx
    lea rcx, [rel l2_ch_state]
    mov [rbx + 80], rcx
    mov [rbx + 88], r14
    mov rax, [rel l2_ch_threads]
.link:
    mov [rbx + 72], rax
    lock cmpxchg [rel l2_ch_threads], rbx
    jne .link" say
    end
    hd-pop
    "    jmp .set
.nomem:
    mov edi, 2
    lea rsi, [rel l2_ch_nomem]
    mov edx, 58
    mov eax, 1
    syscall
    mov edi, 70
    mov eax, 231
    syscall
.slow:
    cmp eax, 3
    jb .begin
    je .ask
    lea rbx, [rel l2_c_stacks]
    xor eax, eax
    jmp .record
.ask:" say
    hd-push
    "    sub rsp, 8
    mov edi, 0x1004
    mov rsi, rsp
    mov eax, 158
    syscall
    pop rax" say
    hd-pop
    "    jmp .gs
.begin:" say
    hd-push
    "    xor eax, eax
    mov ecx, 1
    lock cmpxchg [rel l2_ch_state], ecx
    jne .wait
    sub rsp, 1024
    mov edi, 0x1003
    mov rsi, rsp
    mov eax, 158
    syscall
    mov ebx, 4
    cmp qword [rsp], 0
    je .alone
    mov ebx, 3
    lea rdi, [rel l2_ch_auxv]
    xor esi, esi
    mov eax, 2
    syscall
    test eax, eax
    js .known
    mov edi, eax
    mov rsi, rsp
    mov edx, 1024
    xor eax, eax
    syscall
    mov r9, rax
    mov eax, 3
    syscall
    mov rsi, rsp
.aux:
    sub r9, 16
    js .known
    cmp qword [rsi], 26
    je .hwcap2
    add rsi, 16
    jmp .aux
.hwcap2:
    test byte [rsi + 8], 2
    jz .known
    mov ebx, 2
.known:
    mov qword [rel l2_tls_on], 1
    jmp .done
.alone:
    lea rax, [rel l2_ch_dtop]
    mov [rel l2_c_stacks], rax
    lea rax, [rel l2_ch_rtop]
    mov [rel l2_c_stacks + 8], rax
.done:
    mov [rel l2_ch_state], ebx
    add rsp, 1024
    jmp .begun
.wait:
    pause
    cmp dword [rel l2_ch_state], 1
    je .wait
.begun:" say
    hd-pop
    "    jmp l2_ch_enter
l2_ch_auxv: db \"/proc/self/auxv\", 0
l2_ch_nomem: db \"error: no memory for the stacks of a thread that calls L2\", 10
section .bss
alignb 8
l2_ch_state: resq 1
l2_ch_threads: resq 1
section .text" say
end

#hd-push [*] -> [*]
# The registers of a call's integer arguments kept over a system call.
word hd-push "    push rdi\n    push rsi\n    push rdx\n    push rcx\n    push r8\n    push r9" say end

#hd-pop [*] -> [*]
word hd-pop "    pop r9\n    pop r8\n    pop rcx\n    pop rdx\n    pop rsi\n    pop rdi" say end

#hd-put-leave [*] -> [*]
# l2_ch_leave: the GS base r10; keeps the results.
word hd-put-leave
    "l2_ch_leave:
    cmp dword [rel l2_ch_state], 2
    jne .slow
    db 0xf3, 0x49, 0x0f, 0xae, 0xda
    ret
.slow:
    push rax
    mov edi, 0x1001
    mov rsi, r10
    mov eax, 158
    syscall
    pop rax
    ret" say
end
