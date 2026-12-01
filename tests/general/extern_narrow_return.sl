import stdlib.sl

# A C function's result narrower than 64 bits is sign- or zero-extended
# by its declared type (the companion C function leaves garbage above the
# low bits of rax); a variadic extern's effect counts its extra arguments;
# a move of a 32-bit register to itself (it clears the upper half) is kept
# by the assembly optimizer.

extern int narrow_int()
extern unsigned int narrow_uint()
extern int32_t narrow_i32()
extern uint32_t narrow_u32()
extern short narrow_short()
extern unsigned short narrow_ushort()
extern char narrow_char()
extern signed char narrow_schar()
extern unsigned char narrow_uchar()
extern uint8_t narrow_u8()
extern long narrow_long()
extern int narrow_echo(int x)
extern char* narrow_text()
extern int snprintf(char* buf, long size, const char* fmt, ...)

#low32 [* | x] -> [* | y]
:asm low32 {
    mov rax, [r12]
    mov eax, eax
    mov [r12], rax
}
;

#formatted [* | n] -> [*]
# snprintf of n and n + 1 (a variadic call taking two extra arguments).
word formatted
    32 alloc
    with n buf in
        buf @ 32 "%ld,%ld" drop n @ n @ 1 + 2 snprintf
        buf @ swap write_buf cr
        buf @ 32 free
    end
end

word main
    narrow_int puti cr
    narrow_uint puti cr
    narrow_i32 puti cr
    narrow_u32 puti cr
    narrow_short puti cr
    narrow_ushort puti cr
    narrow_char puti cr
    narrow_schar puti cr
    narrow_uchar puti cr
    narrow_u8 puti cr
    narrow_long puti cr
    -1 narrow_echo puti cr
    -1 narrow_echo 0 < puti cr
    7 narrow_echo puti cr
    -1 low32 puti cr
    41 formatted
    narrow_text dup strlen write_buf cr
    0
end
