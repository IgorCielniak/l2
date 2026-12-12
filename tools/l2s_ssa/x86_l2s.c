/* l2s's entry to the encoder: the instruction (its line, prefixes and all)
 * encoded with its labels not yet placed: its bytes at out (*n of them) and
 * the fields its labels (or the address) fill at fields, five cells each
 * (*nf of them): the field's offset and size, its kind (1 absolute, 2
 * relative to the end of the instruction, | 4 an address's [rel LABEL]),
 * its label as written (NULL: none) and the addend.  NULL, or why it cannot
 * be encoded ("": NASM's table has no such instruction). */
const char *x86_l2s_encode(const char *line, bool default_rel, unsigned char *out, int64_t *n, int64_t *fields,
                           int64_t *nf) {
    X86Insn ins;
    if (!x86_parse(line, &ins, NULL, "", default_rel)) return "cannot read the instruction";
    X86Out o;
    memset(&o, 0, sizeof o);
    const char *bad = x86_encode_core(&ins, &o);
    if (bad) return bad;
    memcpy(out, o.b, o.n);
    *n = (int64_t)o.n;
    for (int i = 0; i < o.nfld; i++) {
        X86Field *f = &o.fld[i];
        fields[5 * i] = f->at;
        fields[5 * i + 1] = f->size;
        fields[5 * i + 2] = (f->rel ? 2 : 1) | (f->rip ? 4 : 0);
        fields[5 * i + 3] = (int64_t)(intptr_t)f->op->symbol;
        fields[5 * i + 4] = f->op->offset;
    }
    *nf = o.nfld;
    return NULL;
}
