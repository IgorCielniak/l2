# What words of other languages are called here (Python, C, JavaScript, Forth): told where a
# word is unknown and nothing nearer explains it (l2s_habits.sl).  One line for each job: the names
# there, in small letters | the word here | its file, when it is imported | what it does, after the word's name.
# tools/l2tests/test_habits.sl compiles each word with its file.

[*] -> [* | names:str]
word habit-names "
strip strip_whitespace trim_string str_trim|trim|str.sl|cuts the blanks off both ends of a text
lstrip trim_start trimstart trimleft trim_left|ltrim|str.sl|cuts the blanks off a text's start
rstrip trim_end trimend trimright trim_right chomp|rtrim|str.sl|cuts the blanks off a text's end
startswith starts_with has_prefix hasprefix str_starts_with begins_with|starts_with?|str.sl|asks whether a text starts with another: `\"abc\" \"ab\" starts_with?`
endswith ends_with has_suffix hassuffix str_ends_with|ends_with?|str.sl|asks whether a text ends with another
strstr strpos indexof str_find str_index stringfind|index_of|str.sl|gives the place of a text in another, -1 for none: `\"abc\" \"b\" index_of`
strrchr rfind rindex lastindexof last_index|last_index_of|str.sl|gives the last place of a text in another, -1 for none
strchr memchr index_of_char char_index find_char|index_of_byte||gives the place of a byte in a text, -1 for none: `\"abc\" 'b' index_of_byte`
includes includes? str_contains contains has_substring|contains?|str.sl|asks whether a text is in another
upper uppercase toupper to_upper_case touppercase str_upper upcase strtoupper ucase|to_upper|str.sl|gives a new text in upper case, `char_upper` one letter
lower lowercase tolower to_lower_case tolowercase str_lower downcase strtolower lcase|to_lower|str.sl|gives a new text in lower case, `char_lower` one letter
strdup str_dup clone_string copy_string str_clone|str_copy|str.sl|gives a copy of a text
strncmp strncasecmp stricmp|streq||compares two texts; cut them first, or ask `starts_with?` (str.sl)
strcmpi equalsignorecase equals_ignore_case eq_ignore_case streqi|streq_ci|str.sl|compares two texts, large and small letters the same
str_eq str= streq? equals string_equal strequal str_equal str_equals|streq||compares two texts: 1 when they are the same
strtok explode str_split string_split tokenize|split|str.sl|gives a list of a text's parts: `\"a b\" \" \" split`; `strlist_get` takes one
splitlines split_lines|lines|str.sl|gives a list of a text's lines
implode str_join string_join|join|str.sl|joins a list of texts with another between them: `l \", \" join`
str_replace replace_all replaceall gsub string_replace|replace|str.sl|replaces each place of a text: `\"a-b\" \"-\" \"+\" replace`
ljust padend pad_end|pad_right|str.sl|fills a text at its end up to a width: `\"ab\" 5 32 pad_right` with blanks
rjust padstart pad_start zfill|pad_left|str.sl|fills a text at its start up to a width: `\"7\" 3 '0' pad_left`
ord char_code charcodeat|u8@||gives the byte at an address: `\"abc\" drop u8@`; a letter stands for its number: `'a'`
char_at charat str_get str_at|u8@||gives the byte at an address; `s i + u8@` is the one at place i
isdigit is_digit isnumeric is_numeric is_number|is_digit?|str.sl|asks whether a byte is a digit
isalpha is_alpha is_letter isletter|is_alpha?|str.sl|asks whether a byte is a letter
isalnum is_alnum is_alphanumeric|is_alnum?|str.sl|asks whether a byte is a letter or a digit
isspace is_space is_whitespace iswhitespace|is_space?|str.sl|asks whether a byte is a blank
isupper is_upper|is_upper?|str.sl|asks whether a byte is a large letter
islower is_lower|is_lower?|str.sl|asks whether a byte is a small letter
strtol strtoul strtoll parseint parse_integer str_to_int string_to_int stoi intval|parse_int|str.sl|reads the number in a text, and says whether it is one
atof strtod parsefloat parse_float str_to_float stof to_float|str>float|float.sl|reads the float in a text, and says whether it is one
int_to_string int_to_str int2str num_to_str number_to_string inttostr int_str ltoa|int>str|str.sl|makes a text of a number
float_to_string float_to_str ftoa float2str|f>str|float.sl|makes a text of a float, `f>str_short` the shortest one
hex tohex to_hex_string int_to_hex inttohex|int>hex|str.sl|writes a number in base 16 into a new text
bin oct int_to_base|int>base|str.sl|writes a number in a base: `5 2 int>base`
snprintf vsprintf asprintf str_format string_format format_string format!|sprintf|fmt.sl|makes a text of values: `5 \"abc\" \"%d %s\" sprintf`
fprintf eprintln eprintln! printerr print_error print_err console.error perror|eputs||writes a text to stderr and ends the line
puts_int print_int printint putint put_int print_number print_num|puti||writes a number, `cr` a new line
putchar print_char printchar put_char write_char putch|putc||writes a byte
newline nl endl print_newline|cr||ends the line
print_hex put_hex printhex|int>hex|str.sl|gives a number in base 16 as a text; `\"%x\" printf` (fmt.sl) writes it
sys.stdout.write process.stdout.write fputs print_string print_str putstr put_str print!|write_buf||writes a text, `puts` ends the line too
read_all_stdin sys.stdin.read stdin_read slurp_stdin|read_stdin|fs.sl|gives all of the standard input as a text, and an error
getchar read_char getch readchar|getc||gives the next byte of the input and an error
calloc zalloc kzalloc alloc_zeroed new_array make_array allocate allocate_memory|alloc||gives memory that is all 0: `100 alloc`; `ADDRESS 100 free` gives it back
memory_copy copy_memory memory_copy! mem_copy copy_bytes bcopy|memcpy||copies bytes: `to from n memcpy`
bzero memclr mem_zero zero_memory|memzero||makes n bytes 0: `address n memzero`
memcmp_eq mem_equal mem_eq bytes_equal|memeq||asks whether n bytes are the same: `a b n memeq`
peek load deref dereference|@||reads the 8 bytes at an address, `u8@` one byte
poke store assign|!||writes 8 bytes: `address value !`; a local or a global has `NAME!`
c@ byte@ peekb load_byte read_byte loadb|u8@||reads the byte at an address
c! byte! pokeb store_byte write_byte storeb|u8!||writes a byte: `address value u8!`
w@ load16 read_u16|u16@||reads 2 bytes
l@ load32 read_u32 dword@|u32@||reads 4 bytes
w! store16 write_u16|u16!||writes 2 bytes
l! store32 write_u32 dword!|u32!||writes 4 bytes
cell+|8 +||adds the size of a cell
sizeof sizeof()|||a struct's size is `NAME.size`; an integer, a float and an address have 8 bytes
typeof type_of instanceof isinstance|||a value has no type while the program runs: types are for the compiler (`%v` in a printf shows a value by its type)
append_to list_append arr_push array_push vec_push push_back pushback arr_append array_append list_push|da_push|dyn_arr.sl|puts a value at the end of a growing list: `l 5 da_push l!`
pop_back popback arr_pop array_pop list_pop vec_pop|da_pop|dyn_arr.sl|takes the last value off a growing list
new_list list_new vec_new new_vec arr_new array_new make_list newlist vec::new|da_new|dyn_arr.sl|makes a growing list with room for n values: `8 da_new`
list_get vec_get arr_at list_at array_get nth|da_get|dyn_arr.sl|gives the value at a place of a growing list: `l 2 da_get`; `arr_get` that of a `[ ... ]` list
list_set vec_set array_set set_at|da_set_at|dyn_arr.sl|puts a value at a place of a growing list: `l 2 VALUE da_set_at`
list_len vec_len array_len array_length count len() arraylen list_length|da_len|dyn_arr.sl|gives the length of a growing list, `arr_len` that of a `[ ... ]` list
extend concat_list list_concat|da_extend|dyn_arr.sl|puts n values at an address at the end of a growing list: `l ADDRESS n da_extend l!`
filter select_if|da_filter|dyn_arr.sl|keeps the values of a growing list for which a word says yes
reduce fold foldl inject accumulate|||a sum is a loop: `0 xs foreach let x in x + end end`
qsort sort_list list_sort sort_array sort_ints std::sort|sort|arr.sl|sorts n cells at an address, `da_sort` (dyn_arr.sl) a growing list
sort_with sort_fn sort_cmp|sort_by|arr.sl|sorts n cells by a word of yours, `da_sort_by` a growing list
reverse reversed|da_reverse|dyn_arr.sl|turns a growing list round
binary_search binarysearch|bsearch|arr.sl|finds a value in n sorted cells
enumerate|||`xs foreach i:x in ... end` gives the place and the element
range() arange|||`0 10 range i in ... end` counts from 0 to 9, `10 for i in ... end` too
dict hashmap hash_map new_map map_new dict_new new_dict hash_new make_map hashmap_new|hm_new|hashmap.sl|makes a map from number to number, `smap_new` (smap.sl) one from text
map_get dict_get hash_get map_find hashmap_get|hm_find|hashmap.sl|gives a key's value and whether it is there, `smap_find` (smap.sl) for a text as key
map_set dict_set hash_set map_put map_insert hashmap_set hashmap_put|hm_set|hashmap.sl|sets a key's value, `smap_set` (smap.sl) for a text as key
map_has has_key haskey containskey map_contains dict_has|hm_contains?|hashmap.sl|asks whether a key is there, `smap_contains?` (smap.sl) for a text as key
set_new new_set hashset make_set|smap_new|smap.sl|a set of texts is a map with 1 as each value; `bitset_new` (bitset.sl) is one of small numbers
queue queue_new new_queue deque|dq_new|deque.sl|makes a queue: `dq_push_back` puts in, `dq_pop_front` takes out
enqueue queue_push|dq_push_back|deque.sl|puts a value at a queue's end
dequeue queue_pop|dq_pop_front|deque.sl|takes a queue's first value
heap priority_queue heapq heappush heappop heap_new|pq_new|pq.sl|makes a queue that gives the smallest first: `pq_push`, `pq_pop`
pow power ** math.pow|ipow|math.sl|raises a whole number to a power, `fpow` (float.sl) a float
sqrt math.sqrt isqrt_f|fsqrt|float.sl|gives the root of a float, `isqrt` (math.sl) that of a whole number
sin math.sin|fsin|float.sl|gives a float's sine
cos math.cos|fcos|float.sl|gives a float's cosine
tan math.tan|ftan|float.sl|gives a float's tangent
atan2 math.atan2|fatan2|float.sl|gives the angle of y and x
exp math.exp|fexp|float.sl|gives e to the power of a float
ln loge math.log|flog|float.sl|gives a float's natural logarithm, `flog2` and `flog10` the others
log2|flog2|float.sl|gives a float's logarithm to base 2, `ilog2` (math.sl) a whole number's
log10|flog10|float.sl|gives a float's logarithm to base 10
floor math.floor|ffloor|float.sl|rounds a float down (`float>int` makes an integer of it)
ceil ceiling math.ceil|fceil|float.sl|rounds a float up
round math.round|fround|float.sl|rounds a float to the nearest whole one
trunc truncate|ftrunc|float.sl|cuts a float's fraction off
isnan is_nan|fnan?|float.sl|asks whether a float is no number
isinf is_inf|finf?|float.sl|asks whether a float is infinite
int_to_float itof i2f s>f|int>float|float.sl|makes a float of an integer
float_to_int ftoi f2i f>s|float>int|float.sl|makes an integer of a float, its fraction cut off
fadd add_float|f+|float.sl|adds two floats
fsub|f-|float.sl|subtracts a float from another
fmul|f*|float.sl|multiplies two floats
fdiv|f/|float.sl|divides a float by another
f>=?|f>|float.sl|compares two floats
fequal feq f=|f==|float.sl|compares two floats
divmod|||`a b / a b %` with locals: `/` gives the quotient, `%` the rest; `floordiv` and `floormod` (math.sl) round down
rem remainder modulo fmodf mod|%||gives the rest of a division, `floormod` (math.sl) one that is never below 0
absolute fabsf labs|abs||gives a number without its sign, `fabs` (float.sl) a float
minimum math.min|min||gives the smaller of two numbers
maximum math.max|max||gives the larger of two numbers
plus add|+||adds two values: `1 2 +`
minus sub subtract|-||subtracts: `5 2 -` is 3
times mul multiply|*||multiplies two values: `2 3 *`
divide|/||divides: `7 2 /` is 3
sign sgn|signum|math.sl|gives -1, 0 or 1
popcnt bit_count bitcount hamming_weight|popcount|math.sl|counts the bits that are 1
random random_int randint rand_int math.random rand_range randrange|rng_range|rand.sl|gives a number of a generator: `g 1 6 rng_range`; `rand` is the simple one
seed set_seed srandom|srand||starts `rand` with a number; rand.sl has better generators
shuffle random_shuffle|rng_shuffle|rand.sl|mixes n cells
now current_time time.time get_time gettime date.now time_now|realtime|time.sl|gives the seconds since 1970 and the nanoseconds, `monotonic_ns` a clock to measure with
sleep time.sleep sleep_s|sleep_seconds|time.sl|waits some seconds
usleep sleep_micros|sleep_us|time.sl|waits some microseconds
delay settimeout wait_ms msleep sleep_millis|sleep_ms|time.sl|waits some milliseconds: `100 sleep_ms`
clock perf_counter performance.now time_ns|monotonic_ns|time.sl|gives nanoseconds to measure with
strftime format_time date_format time_to_string|time_format|time.sl|writes a time by a format: `\"%Y-%m-%d\" SECONDS 0 time_format` (the 0: seconds east of UTC)
exit() quit sys.exit process.exit os.exit terminate bye|exit||ends the program with a status: `0 exit`
panic fatal error die_with panic! crash|die||writes a text to stderr and ends the program with status 1; `throw_msg` (except.sl) is an error that can be caught
args sys.argv get_args command_line process.argv cmdline|arg||gives a program argument as a text: `1 arg` the first; `argc` counts them (and the program's name)
get_env os.getenv environ process.env env|getenv||gives a variable of the environment, and whether it is there: `\"HOME\" getenv`
system os.system shell exec_shell subprocess.run subprocess popen run_command spawn|run_shell|process.sl|runs a shell's command and gives its exit code; `cmd_new` starts a program with arguments, `shell_output` gives what it writes
pid os.getpid|getpid|process.sl|gives the process's number
file_read_all read_text load_file readall slurp file_get readfilesync fs.readfilesync|file_read|fs.sl|gives a file's text and an error: `\"a.txt\" file_read`
write_text save_file file_put_contents spit fs.writefilesync file_save|file_write|fs.sl|writes a text as a whole file and gives an error: `\"a.txt\" \"text\" file_write`
append_file file_append_text append_to_file|file_append|fs.sl|writes a text at a file's end
delete_file remove_file file_delete os.remove unlink_file file_remove rm|unlink|fs.sl|deletes a file
isfile is_file os.path.isfile|is_file?|fs.sl|asks whether a path is a file
isdir is_dir os.path.isdir is_directory|is_dir?|fs.sl|asks whether a path is a directory
list_dir readdir os.listdir ls scandir read_dir dir_list|listdir|fs.sl|gives the names in a directory (`dl_len`, `dl_name`, `dl_free`)
makedirs mkdirp mkdir_all create_dir make_dir|mkdir_p|fs.sl|makes a directory and those above it
rmtree remove_dir_all rm_rf delete_dir|rm_tree|fs.sl|deletes a directory with all in it
move_file rename_file os.rename mv|rename|fs.sl|gives a file another name
filesize file_length stat getsize|file_size|fs.sl|gives a file's size and an error
basename filename os.path.basename|path_base|fs.sl|gives a path's last part
dirname parent_dir|path_dir|fs.sl|gives a path without its last part
extname file_extension splitext|path_ext|fs.sl|gives a path's extension
pathjoin os.path.join join_path joinpath|path_join|fs.sl|joins two parts of a path
cwd pwd os.getcwd current_dir|getcwd|fs.sl|gives the current directory
try_catch except rescue on_error|||`try CODE catch ERROR CODE end` catches what CODE throws (`import except.sl`)
throw_error throw_new raise_error|throw_msg|except.sl|throws an error with a text: `\"what is wrong\" throw_msg`
assert_eq assert_equal assertequal assertequals expect|assert=|test.sl|compares two numbers in a `test \"name\" ... end`, `assert-str=` two texts (run them with `l2 test`)
json.parse json.loads json_decode json_loads parse_json|json_parse|json.sl|reads a JSON text; `json_get` takes a field, `json_free` gives it back
json.dumps json_encode json_dumps to_json json.stringify json_stringify|json_to_str|json.sl|writes a JSON value as a text
re.match regex_match regex_test preg_match re_match|regex_matches?|regex.sl|asks whether a pattern occurs in a text: `\"abab\" \"(ab)+\" regex_matches?`
re.search regex_find regexec|regex_search|regex.sl|finds the first place of a pattern that `regex_compile` made; `regex_group` gives the place
re.sub regex_sub preg_replace|regex_replace|regex.sl|replaces each place of a pattern that `regex_compile` made
md5 sha sha256sum hash_sha256|sha256_hex|hash.sl|writes the SHA-256 of a text in hex to 64 bytes of yours: `TEXT ADDRESS sha256_hex`
hash hashcode hash_code|fnv1a64|hash.sl|gives a fast 64-bit hash of a text
crc|crc32|hash.sl|gives the CRC-32 of a text
b64encode base64 btoa base64encode|base64_encode|encoding.sl|writes bytes as base64
b64decode atob base64decode|base64_decode|encoding.sl|reads base64
urlencode encodeuricomponent url_quote|url_encode|encoding.sl|writes a text for a URL
urldecode decodeuricomponent url_unquote|url_decode|encoding.sl|reads a text of a URL
hexlify bytes_to_hex|to_hex|encoding.sl|writes bytes in hex
unhexlify hex_to_bytes fromhex|from_hex|encoding.sl|reads hex
fetch http_request requests.get curl urlopen wget|http_get|web/client.sl|gets a page; `http_fetch` sends any request
create_thread pthread_create thread_create new_thread std::thread thread_start|thread_spawn|threads.sl|starts a word as a thread: `&word ARGUMENT thread_spawn`
join_thread pthread_join|thread_join|threads.sl|waits for a thread and gives its result
lock pthread_mutex_lock acquire mutex|mutex_lock|threads.sl|takes a lock that `mutex_new` made; `m with-lock ... end` gives it back too
unlock pthread_mutex_unlock release|mutex_unlock|threads.sl|gives a lock back
go goroutine async await promise coroutine async_def|||`task-group q( CODE ) task_start q( CODE ) task_start end` runs pieces of code side by side and waits for them (`import taskgroup.sl`)
channel make_chan new_channel|chan_new|threads.sl|makes a channel with room for n values: `chan_put`, `chan_get`
sigaction on_signal signal.signal|signal_handle|process.sl|calls a word of yours at a signal
htons16|htons|net.sl|turns a port number's bytes round
socket connect create_connection|tcp_connect|net.sl|opens a connection to an address and a port
listen create_server bind|tcp_listen|net.sl|opens a port for connections
accept|tcp_accept|net.sl|takes the next connection
isatty? is_tty is_terminal|isatty|termios.sl|asks whether a descriptor is a terminal
clear clear_screen cls|term_clear|term.sl|clears the terminal
gotoxy move_cursor set_cursor at-xy|term_goto|term.sl|moves the terminal's cursor
uuid uuid_v4 uuidv4 generate_uuid|uuid4|uuid.sl|makes a random UUID
?dup|||`dup if ... else drop end` is what `?dup if ... then` does
-rot3 rot2|-rot||moves the top value under the two below it
roll|||there is no `roll`; `rot` and `-rot` turn three values, `N pick` copies one; names do it all: `let a b c in`
2rot 2nip 2tuck|||four values and more are easier with names: `let a b c d in ... end`
r>drop r>_|rdrop||drops the return stack's top
constant defconst #define final static|||`const NAME VALUE`, outside the words, makes a constant
variable var defvar create allot auto|||`0 let n in ... end` makes a local, `global NAME:int` (`import lang/gvars.sl`) one for the whole program
func def fun proc procedure sub_ void method|||`word NAME ... end` makes a word; `q( ... )` is code as a value (`import lang/quot.sl`)
class interface trait impl extends object new|||`struct NAME field x int ... end` holds values together; words take it: `[* | p:NAME] -> [*]`
switch select_case cond|||a choice by a value is `5 match [1] => CODE [_] => CODE end`
foreach() foreach_in each foreach for_each loop_over|foreach|lang/foreach.sl|goes over a list: `xs foreach let x in ... end end`
loop do? forever while_true repeat until|||`begin ... again` repeats until a `break`, `while TEST do ... end` while the test holds, `5 for i in ... end` five times
next end_loop leave last_loop|||`continue` goes on with the next round, `break` leaves the loop
unless ifnot if_not|||`TEST not if ... end`
then_else endif fi esac end_if endwhile done|||an `if`, a loop and a word all end with `end`
self this super|||a word takes the value it works on from the stack: `let p:Point in p.x@ end`
public private_ export module package namespace require include #include use using from|||`import FILE.sl`, outside the words, brings a file's words in; what stands after `private` stays in the file
pass noop no-op ...|||nothing has to stand where nothing is done: a comment inside says that an empty `if ... end` is meant
undefined none nullptr null? nullopt|0||no address is 0
is_none is_null isnull isnull? is_nil|0 ==||asks whether an address is none
bool boolean|||`n 0 !=` makes 1 or 0 of a number; `b:bool` is the type
char_to_int digit_to_int ctoi|digit_value|str.sl|gives a digit's number: `'7' 10 digit_value`
swap2|2swap||swaps two pairs
copy clone|||`str_copy` (str.sl) copies a text, `da_clone` (dyn_arr.sl) a growing list
time_diff elapsed|elapsed_ms|time.sl|gives the milliseconds since `timer_start`
dbg debug dump_stack .s print_stack|dump|debug.sl|`3 dump` writes the 3 top values; `l2 db FILE.sl` is the debugger
"
end

# The line of a name: its three last parts (no texts: it has none).
[*, a:ptr | n:int] -> [*, word:str, file:str | help:str]
word habit-of
    habit-names let a n t:str in
        t drop dup t nip + let p past in
            # (each name has a space or the line's start before it, a space or the | after it)
            while p past < do
                while p u8@ '|' != p u8@ '\n' != and do
                    0 let k in
                        while p k + u8@ 32 > p k + u8@ '|' != and do 1 k+! end
                        k n == and-if p a n habit-same? end if p habit-parts ret end
                        k p+!
                        while p u8@ ' ' == do 1 p+! end
                    end
                end
                while p past < and-if p u8@ '\n' != end do 1 p+! end
                1 p+!
            end
        end
    end
    "" "" ""
end

# The n bytes at p, which are small letters, are the name's.
[*, p:ptr, a:ptr | n:int] -> [* | bool]
word habit-same?
    let p a n in
        n for i in
            a i + u8@ dup 'A' >= over 'Z' <= and if 32 + end p i + u8@ != if 0 ret end
        end
        1
    end
end

# What stands after the names, which p is in.
[* | p:ptr] -> [*, word:str, file:str | help:str]
word habit-parts
    let p in
        while p u8@ '|' != do 1 p+! end 1 p+!
        3 for i in
            p 0 let from n in
                while p u8@ i 2 == if '\n' else '|' end != do 1 p+! 1 n+! end
                1 p+!
                from n
            end
        end
    end
end
