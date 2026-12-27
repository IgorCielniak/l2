# greet - what the two programs share

# "Hello, NAME!" on a line.
[*, name:ptr | name_len:int] -> [*]
word greet "Hello, " write_buf write_buf "!" puts end
