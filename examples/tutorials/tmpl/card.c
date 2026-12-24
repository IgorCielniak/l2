/* card - fills in a text from stdin: card NAME=VALUE ... */
#include <stdio.h>
#include <string.h>
#include "libtmpl.h"

/* The value of a name in argv (user), or NULL. */
static const char *lookup(const char *name, size_t len, void *user)
{
    for (char **arg = user; *arg; arg++)
        if (strncmp(*arg, name, len) == 0 && (*arg)[len] == '=')
            return *arg + len + 1;
    return NULL;
}

int main(int argc, char **argv)
{
    char text[4096];
    size_t len = fread(text, 1, sizeof text, stdin);
    TmplError err;
    const char *out;
    size_t out_len;

    (void)argc;
    TmplStatus status = tmpl_render(text, len, (void *)lookup, argv + 1, &err, &out, &out_len);
    if (status != TmplStatus_ok) {
        fprintf(stderr, "card: line %d, column %d: %s\n", (int)err.line, (int)err.column,
                status == TmplStatus_unclosed ? "a { without a }" : "no value for this name");
        return 1;
    }
    fwrite(out, 1, out_len, stdout);
    tmpl_free(out, out_len);
    return 0;
}
