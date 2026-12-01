/* One function under several names, each declared with another return
 * type: it leaves 0x123456789abcfffb in rax, so only the low bits of the
 * declared type are its result (the ABI leaves the rest undefined). */
__asm__(
    ".text\n"
    ".globl narrow_int, narrow_uint, narrow_i32, narrow_u32, narrow_short, narrow_ushort\n"
    ".globl narrow_char, narrow_schar, narrow_uchar, narrow_u8, narrow_long\n"
    "narrow_int:\n"
    "narrow_uint:\n"
    "narrow_i32:\n"
    "narrow_u32:\n"
    "narrow_short:\n"
    "narrow_ushort:\n"
    "narrow_char:\n"
    "narrow_schar:\n"
    "narrow_uchar:\n"
    "narrow_u8:\n"
    "narrow_long:\n"
    "    movabsq $0x123456789abcfffb, %rax\n"
    "    ret\n");

/* The int argument back (a sign-extended -1 or a small number). */
int narrow_echo(int x) {
    return x;
}

/* A pointer to char is a whole cell, not a char. */
const char *narrow_text(void) {
    return "a char* result";
}
