# greet - what the two programs share

#greet [*, name | name_len] -> [*]
# "Hello, NAME!" on a line.
word greet "Hello, " write_buf write_buf "!" puts end
