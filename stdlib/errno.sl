# errno - the Linux error numbers: constants, names and messages
#
#   import errno.sl
#   import fs.sl                      # open_file
#
#   "/nope" O_RDONLY 0 open_file nip  # -2
#   dup errno_name puts               # ENOENT
#   strerror puts                     # No such file or directory
#
# A word that can fail leaves an Err on top: 0, or the error's number with a
# minus (-2 for ENOENT).  The constants here are the positive numbers, as in
# C, so a test reads `err ENOENT neg ==`.  errno_name and strerror take
# either sign.

import core/core.sl

const EPERM 1
const ENOENT 2
const ESRCH 3
const EINTR 4
const EIO 5
const ENXIO 6
const E2BIG 7
const ENOEXEC 8
const EBADF 9
const ECHILD 10
const EAGAIN 11
const EWOULDBLOCK 11
const ENOMEM 12
const EACCES 13
const EFAULT 14
const ENOTBLK 15
const EBUSY 16
const EEXIST 17
const EXDEV 18
const ENODEV 19
const ENOTDIR 20
const EISDIR 21
const EINVAL 22
const ENFILE 23
const EMFILE 24
const ENOTTY 25
const ETXTBSY 26
const EFBIG 27
const ENOSPC 28
const ESPIPE 29
const EROFS 30
const EMLINK 31
const EPIPE 32
const EDOM 33
const ERANGE 34
const EDEADLK 35
const EDEADLOCK 35
const ENAMETOOLONG 36
const ENOLCK 37
const ENOSYS 38
const ENOTEMPTY 39
const ELOOP 40
const ENOMSG 42
const EIDRM 43
const ECHRNG 44
const EL2NSYNC 45
const EL3HLT 46
const EL3RST 47
const ELNRNG 48
const EUNATCH 49
const ENOCSI 50
const EL2HLT 51
const EBADE 52
const EBADR 53
const EXFULL 54
const ENOANO 55
const EBADRQC 56
const EBADSLT 57
const EBFONT 59
const ENOSTR 60
const ENODATA 61
const ETIME 62
const ENOSR 63
const ENONET 64
const ENOPKG 65
const EREMOTE 66
const ENOLINK 67
const EADV 68
const ESRMNT 69
const ECOMM 70
const EPROTO 71
const EMULTIHOP 72
const EDOTDOT 73
const EBADMSG 74
const EOVERFLOW 75
const ENOTUNIQ 76
const EBADFD 77
const EREMCHG 78
const ELIBACC 79
const ELIBBAD 80
const ELIBSCN 81
const ELIBMAX 82
const ELIBEXEC 83
const EILSEQ 84
const ERESTART 85
const ESTRPIPE 86
const EUSERS 87
const ENOTSOCK 88
const EDESTADDRREQ 89
const EMSGSIZE 90
const EPROTOTYPE 91
const ENOPROTOOPT 92
const EPROTONOSUPPORT 93
const ESOCKTNOSUPPORT 94
const ENOTSUP 95
const EOPNOTSUPP 95
const EPFNOSUPPORT 96
const EAFNOSUPPORT 97
const EADDRINUSE 98
const EADDRNOTAVAIL 99
const ENETDOWN 100
const ENETUNREACH 101
const ENETRESET 102
const ECONNABORTED 103
const ECONNRESET 104
const ENOBUFS 105
const EISCONN 106
const ENOTCONN 107
const ESHUTDOWN 108
const ETOOMANYREFS 109
const ETIMEDOUT 110
const ECONNREFUSED 111
const EHOSTDOWN 112
const EHOSTUNREACH 113
const EALREADY 114
const EINPROGRESS 115
const ESTALE 116
const EUCLEAN 117
const ENOTNAM 118
const ENAVAIL 119
const EISNAM 120
const EREMOTEIO 121
const EDQUOT 122
const ENOMEDIUM 123
const EMEDIUMTYPE 124
const ECANCELED 125
const ENOKEY 126
const EKEYEXPIRED 127
const EKEYREVOKED 128
const EKEYREJECTED 129
const EOWNERDEAD 130
const ENOTRECOVERABLE 131
const ERFKILL 132

# The constant's name of the error (also of its number without the minus): "ENOENT" for 2;
# "" for a number with none.
[* | err:Err] -> [*, addr:ptr | len:int]
word errno_name
    abs match
        [1] => "EPERM"
        [2] => "ENOENT"
        [3] => "ESRCH"
        [4] => "EINTR"
        [5] => "EIO"
        [6] => "ENXIO"
        [7] => "E2BIG"
        [8] => "ENOEXEC"
        [9] => "EBADF"
        [10] => "ECHILD"
        [11] => "EAGAIN"
        [12] => "ENOMEM"
        [13] => "EACCES"
        [14] => "EFAULT"
        [15] => "ENOTBLK"
        [16] => "EBUSY"
        [17] => "EEXIST"
        [18] => "EXDEV"
        [19] => "ENODEV"
        [20] => "ENOTDIR"
        [21] => "EISDIR"
        [22] => "EINVAL"
        [23] => "ENFILE"
        [24] => "EMFILE"
        [25] => "ENOTTY"
        [26] => "ETXTBSY"
        [27] => "EFBIG"
        [28] => "ENOSPC"
        [29] => "ESPIPE"
        [30] => "EROFS"
        [31] => "EMLINK"
        [32] => "EPIPE"
        [33] => "EDOM"
        [34] => "ERANGE"
        [35] => "EDEADLK"
        [36] => "ENAMETOOLONG"
        [37] => "ENOLCK"
        [38] => "ENOSYS"
        [39] => "ENOTEMPTY"
        [40] => "ELOOP"
        [42] => "ENOMSG"
        [43] => "EIDRM"
        [44] => "ECHRNG"
        [45] => "EL2NSYNC"
        [46] => "EL3HLT"
        [47] => "EL3RST"
        [48] => "ELNRNG"
        [49] => "EUNATCH"
        [50] => "ENOCSI"
        [51] => "EL2HLT"
        [52] => "EBADE"
        [53] => "EBADR"
        [54] => "EXFULL"
        [55] => "ENOANO"
        [56] => "EBADRQC"
        [57] => "EBADSLT"
        [59] => "EBFONT"
        [60] => "ENOSTR"
        [61] => "ENODATA"
        [62] => "ETIME"
        [63] => "ENOSR"
        [64] => "ENONET"
        [65] => "ENOPKG"
        [66] => "EREMOTE"
        [67] => "ENOLINK"
        [68] => "EADV"
        [69] => "ESRMNT"
        [70] => "ECOMM"
        [71] => "EPROTO"
        [72] => "EMULTIHOP"
        [73] => "EDOTDOT"
        [74] => "EBADMSG"
        [75] => "EOVERFLOW"
        [76] => "ENOTUNIQ"
        [77] => "EBADFD"
        [78] => "EREMCHG"
        [79] => "ELIBACC"
        [80] => "ELIBBAD"
        [81] => "ELIBSCN"
        [82] => "ELIBMAX"
        [83] => "ELIBEXEC"
        [84] => "EILSEQ"
        [85] => "ERESTART"
        [86] => "ESTRPIPE"
        [87] => "EUSERS"
        [88] => "ENOTSOCK"
        [89] => "EDESTADDRREQ"
        [90] => "EMSGSIZE"
        [91] => "EPROTOTYPE"
        [92] => "ENOPROTOOPT"
        [93] => "EPROTONOSUPPORT"
        [94] => "ESOCKTNOSUPPORT"
        [95] => "EOPNOTSUPP"
        [96] => "EPFNOSUPPORT"
        [97] => "EAFNOSUPPORT"
        [98] => "EADDRINUSE"
        [99] => "EADDRNOTAVAIL"
        [100] => "ENETDOWN"
        [101] => "ENETUNREACH"
        [102] => "ENETRESET"
        [103] => "ECONNABORTED"
        [104] => "ECONNRESET"
        [105] => "ENOBUFS"
        [106] => "EISCONN"
        [107] => "ENOTCONN"
        [108] => "ESHUTDOWN"
        [109] => "ETOOMANYREFS"
        [110] => "ETIMEDOUT"
        [111] => "ECONNREFUSED"
        [112] => "EHOSTDOWN"
        [113] => "EHOSTUNREACH"
        [114] => "EALREADY"
        [115] => "EINPROGRESS"
        [116] => "ESTALE"
        [117] => "EUCLEAN"
        [118] => "ENOTNAM"
        [119] => "ENAVAIL"
        [120] => "EISNAM"
        [121] => "EREMOTEIO"
        [122] => "EDQUOT"
        [123] => "ENOMEDIUM"
        [124] => "EMEDIUMTYPE"
        [125] => "ECANCELED"
        [126] => "ENOKEY"
        [127] => "EKEYEXPIRED"
        [128] => "EKEYREVOKED"
        [129] => "EKEYREJECTED"
        [130] => "EOWNERDEAD"
        [131] => "ENOTRECOVERABLE"
        [132] => "ERFKILL"
        [_] => ""
    end
end

# The message for the error (also for its number without the minus), as C's
# strerror words it: "No such file or directory" for 2; "Unknown error" for a number
# with none.
[* | err:Err] -> [*, addr:ptr | len:int]
word strerror
    abs match
        [1] => "Operation not permitted"
        [2] => "No such file or directory"
        [3] => "No such process"
        [4] => "Interrupted system call"
        [5] => "Input/output error"
        [6] => "No such device or address"
        [7] => "Argument list too long"
        [8] => "Exec format error"
        [9] => "Bad file descriptor"
        [10] => "No child processes"
        [11] => "Resource temporarily unavailable"
        [12] => "Cannot allocate memory"
        [13] => "Permission denied"
        [14] => "Bad address"
        [15] => "Block device required"
        [16] => "Device or resource busy"
        [17] => "File exists"
        [18] => "Invalid cross-device link"
        [19] => "No such device"
        [20] => "Not a directory"
        [21] => "Is a directory"
        [22] => "Invalid argument"
        [23] => "Too many open files in system"
        [24] => "Too many open files"
        [25] => "Inappropriate ioctl for device"
        [26] => "Text file busy"
        [27] => "File too large"
        [28] => "No space left on device"
        [29] => "Illegal seek"
        [30] => "Read-only file system"
        [31] => "Too many links"
        [32] => "Broken pipe"
        [33] => "Numerical argument out of domain"
        [34] => "Numerical result out of range"
        [35] => "Resource deadlock avoided"
        [36] => "File name too long"
        [37] => "No locks available"
        [38] => "Function not implemented"
        [39] => "Directory not empty"
        [40] => "Too many levels of symbolic links"
        [42] => "No message of desired type"
        [43] => "Identifier removed"
        [44] => "Channel number out of range"
        [45] => "Level 2 not synchronized"
        [46] => "Level 3 halted"
        [47] => "Level 3 reset"
        [48] => "Link number out of range"
        [49] => "Protocol driver not attached"
        [50] => "No CSI structure available"
        [51] => "Level 2 halted"
        [52] => "Invalid exchange"
        [53] => "Invalid request descriptor"
        [54] => "Exchange full"
        [55] => "No anode"
        [56] => "Invalid request code"
        [57] => "Invalid slot"
        [59] => "Bad font file format"
        [60] => "Device not a stream"
        [61] => "No data available"
        [62] => "Timer expired"
        [63] => "Out of streams resources"
        [64] => "Machine is not on the network"
        [65] => "Package not installed"
        [66] => "Object is remote"
        [67] => "Link has been severed"
        [68] => "Advertise error"
        [69] => "Srmount error"
        [70] => "Communication error on send"
        [71] => "Protocol error"
        [72] => "Multihop attempted"
        [73] => "RFS specific error"
        [74] => "Bad message"
        [75] => "Value too large for defined data type"
        [76] => "Name not unique on network"
        [77] => "File descriptor in bad state"
        [78] => "Remote address changed"
        [79] => "Can not access a needed shared library"
        [80] => "Accessing a corrupted shared library"
        [81] => ".lib section in a.out corrupted"
        [82] => "Attempting to link in too many shared libraries"
        [83] => "Cannot exec a shared library directly"
        [84] => "Invalid or incomplete multibyte or wide character"
        [85] => "Interrupted system call should be restarted"
        [86] => "Streams pipe error"
        [87] => "Too many users"
        [88] => "Socket operation on non-socket"
        [89] => "Destination address required"
        [90] => "Message too long"
        [91] => "Protocol wrong type for socket"
        [92] => "Protocol not available"
        [93] => "Protocol not supported"
        [94] => "Socket type not supported"
        [95] => "Operation not supported"
        [96] => "Protocol family not supported"
        [97] => "Address family not supported by protocol"
        [98] => "Address already in use"
        [99] => "Cannot assign requested address"
        [100] => "Network is down"
        [101] => "Network is unreachable"
        [102] => "Network dropped connection on reset"
        [103] => "Software caused connection abort"
        [104] => "Connection reset by peer"
        [105] => "No buffer space available"
        [106] => "Transport endpoint is already connected"
        [107] => "Transport endpoint is not connected"
        [108] => "Cannot send after transport endpoint shutdown"
        [109] => "Too many references: cannot splice"
        [110] => "Connection timed out"
        [111] => "Connection refused"
        [112] => "Host is down"
        [113] => "No route to host"
        [114] => "Operation already in progress"
        [115] => "Operation now in progress"
        [116] => "Stale file handle"
        [117] => "Structure needs cleaning"
        [118] => "Not a XENIX named type file"
        [119] => "No XENIX semaphores available"
        [120] => "Is a named type file"
        [121] => "Remote I/O error"
        [122] => "Disk quota exceeded"
        [123] => "No medium found"
        [124] => "Wrong medium type"
        [125] => "Operation canceled"
        [126] => "Required key not available"
        [127] => "Key has expired"
        [128] => "Key has been revoked"
        [129] => "Key was rejected by service"
        [130] => "Owner died"
        [131] => "State not recoverable"
        [132] => "Operation not possible due to RF-kill"
        [_] => "Unknown error"
    end
end
