import stdlib.sl
import helper.sl
import other.sl

extern int puts(const char *s)
word cstr "hi" drop puts drop end

word main helper_used drop cstr 0 end
