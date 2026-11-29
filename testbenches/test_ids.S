# test_ids.S: misa, mvendorid, marchid, mimpid, mhartid
# results at 0x400 + 4*n, DONE marker at [60]
#
# [0] misa                    -> 40141101
# [1] mvendorid               -> 0
# [2] marchid                 -> 0
# [3] mimpid                  -> 0
# [4] mhartid                 -> 0
# [5] csrw misa, then read    -> 40141101 (WARL: ignored)
# [6] csrw mhartid            -> 2 (illegal: read-only)
# [7] unexpected trap         -> 0
# [60] DONE

    .section .text
    .globl _start
    .equ RESULTS, 0x400

_start:
    li x31, RESULTS
    sw x0, 28(x31) # [7] = 0
    addi x18, x31, 28 # box -> [7]
    la t0, handler
    csrw mtvec, t0
    csrr t0, misa
    sw t0, 0(x31) # [0] misa
    csrr t0, mvendorid
    sw t0, 4(x31) # [1] mvendorid
    csrr t0, marchid
    sw t0, 8(x31) # [2] marchid
    csrr t0, mimpid
    sw t0, 12(x31) # [3] mimpid
    csrr t0, mhartid
    sw t0, 16(x31) # [4] mhartid
    csrw misa, x0
    csrr t0, misa
    sw t0, 20(x31) # [5] misa after write 0
    # [6]
    li t0, 0x77
    sw t0, 24(x31) # junk: overwritten only if it traps
    addi x18, x31, 24 # box -> [6]
    csrw mhartid, x0
    li t0, 0xD0E0000D
    sw t0, 240(x31)
done:
    j done

handler:
    csrr t0, mcause
    sw t0, 0(x18)
    csrr t0, mepc
    addi t0, t0, 4
    csrw mepc, t0
    mret
