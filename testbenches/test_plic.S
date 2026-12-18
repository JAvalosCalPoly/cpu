# test_plic.S: uart rx -> plic -> MEI, then SEI delegated to S
    .section .text
    .globl _start
    .equ RESULTS, 0x400  # [0] mcause [1] claim [2] byte [3] m hits [4] mip after
                         # [5] scause [6] claim [7] byte [8] s hits [9] mie kept, [60] DONE
    .equ PLIC, 0x0C000000
    .equ PRIO1, 0x000004
    .equ EN0, 0x002000
    .equ EN1, 0x002080
    .equ TH0, 0x200000
    .equ CC0, 0x200004
    .equ TH1, 0x201000
    .equ CC1, 0x201004
    .equ UART_RX, 0x10000004

_start:
    li x31, RESULTS
    li s0, PLIC
    li s1, UART_RX
    sw x0, 12(x31)       # m hits = 0
    sw x0, 32(x31)       # s hits = 0
    la t0, m_handler
    csrw mtvec, t0
    la t0, s_handler
    csrw stvec, t0

    # plic: src1 prio 1, ctx0 on, th 0
    li t0, 1
    li t1, PRIO1
    add t1, s0, t1
    sw t0, 0(t1)
    li t0, 1 << 1
    li t1, EN0
    add t1, s0, t1
    sw t0, 0(t1)
    li t1, TH0
    add t1, s0, t1
    sw x0, 0(t1)

    # M: MEIE + MIE
    li t0, 1 << 11
    csrw mie, t0
    csrsi mstatus, 1 << 3

    # wait for the M handler
wait_m:
    lw t0, 12(x31)
    beqz t0, wait_m

    # mepc write must not touch mie
    csrr t0, mie
    sw t0, 36(x31)

    # switch: ctx0 off, ctx1 on, SEI to S
    li t1, EN0
    add t1, s0, t1
    sw x0, 0(t1)
    li t0, 1 << 1
    li t1, EN1
    add t1, s0, t1
    sw t0, 0(t1)
    li t1, TH1
    add t1, s0, t1
    sw x0, 0(t1)
    li t0, 1 << 9
    csrw mideleg, t0
    li t0, 1 << 9
    csrw mie, t0         # SEIE only
    li t0, (1 << 11) | (1 << 5)
    csrw mstatus, t0     # MPP = S, SPIE = 1
    la t0, s_code
    csrw mepc, t0
    mret

s_code:
    csrsi sstatus, 1 << 1  # SIE
wait_s:
    lw t0, 32(x31)
    beqz t0, wait_s
    ecall                # done, back to M

m_handler:
    csrr t0, mcause
    bgez t0, m_exc       # not an interrupt
    sw t0, 0(x31)
    li t1, CC0
    add t1, s0, t1
    lw t2, 0(t1)         # claim
    sw t2, 4(x31)
    lw t3, 0(s1)         # read byte, pops
    sw t3, 8(x31)
    sw t2, 0(t1)         # complete
    lw t0, 12(x31)
    addi t0, t0, 1
    sw t0, 12(x31)       # m hits
    csrr t0, mip
    sw t0, 16(x31)
    csrr t0, mepc
    csrw mepc, t0        # touch mepc
    mret

m_exc:
    li t0, 0xD0E0000D
    sw t0, 240(x31)
done:
    j done

s_handler:
    csrr t0, scause
    sw t0, 20(x31)
    li t1, CC1
    add t1, s0, t1
    lw t2, 0(t1)         # claim
    sw t2, 24(x31)
    lw t3, 0(s1)         # read byte
    sw t3, 28(x31)
    sw t2, 0(t1)         # complete
    lw t0, 32(x31)
    addi t0, t0, 1
    sw t0, 32(x31)       # s hits
    sret
