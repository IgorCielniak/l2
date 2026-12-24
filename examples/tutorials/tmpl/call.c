/* L2 can call a C function by its name only, not by its address.  This does it. */
#include <stddef.h>

const char *tmpl_call_lookup(const char *(*lookup)(const char *name, size_t len, void *user),
                             const char *name, size_t len, void *user)
{
    return lookup(name, len, user);
}
