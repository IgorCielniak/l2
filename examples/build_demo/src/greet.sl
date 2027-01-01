# greet - what the two programs share

# "Hello, NAME!" on a line.
[* | name:str] -> [*]
word greet "Hello, " write_buf write_buf "!" puts end
