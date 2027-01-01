import stdlib.sl

# An mmap anomaly (a group of the memory report) and an fd left open: the
# fd report's groups are counted afresh.
word main
    65536 4096 syscall.munmap drop
    "/dev/null" drop O_RDONLY 0 syscall.open drop
    0
end
