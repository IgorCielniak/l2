# The free list of the hma.sl heap, and the stack, after each halloc and hfree.
#
#   l2 run examples/hma_test.sl

import hma.sl
import debug.sl

word main
    10 halloc
    halloc_dump
    "----------- stack dump -------------" puts
    3 dump
    "------------------------------------" puts
    hfree
    halloc_dump
    "------------------------------------" puts
    20 halloc
    30 halloc

    "----------- blocks dump2 -----------" puts
    halloc_dump
    "------------------------------------" puts

    swap hfree
    halloc_dump
    "------- stack dump ----------------" puts
    10 dump
    "-----------------------------------" puts
    "---- free last and dump blocks ----" puts
    hfree

    halloc_dump

    "---------- stack dump ------------" puts
    10 dump
end

