# test_sstc.S: S-mode timer via stimecmp (Sstc)
# results at 0x400 + 4*n, DONE marker at [60]
#
# [0] S timer interrupt: scause        -> 80000005
# [1] S handler ran                    -> 1
# [2] unexpected M trap (mcause)       -> 0
# [3] S csrr stimecmp, STCE = 0        -> 2 (illegal)
# [4] S csrr stimecmp, TM = 0          -> 2 (illegal)
# [60] DONE

    .section .text
    .globl _start
    .equ RESULTS, 0x400

_start:                         # M mode
    li x31, RESULTS
    sw x0, 4(x31)               # [1] = 0
    sw x0, 8(x31)               # [2] = 0
    li x20, 0                   # ecall counter
    la t0, m_handler
    csrw mtvec, t0
    li t0, 1 << 31
    csrw menvcfgh, t0
    li t0, 2
    csrw mcounteren, t0
    li t0, 1 << 5
    csrs mideleg, t0
    csrs mie, t0
    li t0, 1 << 11              # MPP = S
    csrw mstatus, t0
    la t0, s_code
    csrw mepc, t0
    mret

s_code:                         # S mode
    la t0, s_handler
    csrw stvec, t0
    csrsi sstatus, 2
    # [0] [1] arm the timer ~50 ticks ahead
    rdtime t0
    addi t0, t0, 50
    li t1, -1
    csrw stimecmp, t1
    csrw stimecmph, x0
    csrw stimecmp, t0
    #   stimecmp = -1, stimecmph = 0, stimecmp = t0
wait:
    lw t0, 4(x31)
    beqz t0, wait
    # [3] STCE = 0 -> stimecmp illegal from S
    ecall                       # M clears STCE
    addi x18, x31, 12           # x18 -> [3]
    csrr t0, stimecmp           # should trap

    # [4] STCE = 1, TM = 0 -> still illegal
    ecall                       # M sets STCE, clears TM
    addi x18, x31, 16           # x18 -> [4]
    csrr t0, stimecmp           # should trap

    ecall                       # third ecall: finish

s_handler:                      # S mode, timer interrupt
    csrr t0, scause
    sw t0, 0(x31)
    lw t0, 4(x31)
    addi t0, t0, 1
    sw t0, 4(x31)
    li t0, -1
    csrw stimecmp, t0
    csrw stimecmph, t0
    sret

m_handler:                      # M mode
    csrr t0, mcause
    li t1, 9
    beq t0, t1, from_s_ecall    # ecall from S
    li t1, 2
    beq t0, t1, illegal
    # anything else is unexpected: log it, stop (no DONE)
    sw t0, 8(x31)
    j done

illegal:                        # log cause, skip instr
    sw t0, 0(x18)
    csrr t1, mepc
    addi t1, t1, 4
    csrw mepc, t1
    mret

from_s_ecall:
    addi x20, x20, 1
    csrr t1, mepc
    addi t1, t1, 4              # past the ecall
    csrw mepc, t1
    li t1, 1
    beq x20, t1, e1
    li t1, 2
    beq x20, t1, e2
    j finish
e1:
    csrw menvcfgh, x0
    mret                        # back to S (MPP = S)
e2:
    li t1, 1 << 31
    csrw menvcfgh, t1
    csrw mcounteren, x0
    mret

finish:
    li t0, 0xD0E0000D
    sw t0, 240(x31)
done:
    j done
