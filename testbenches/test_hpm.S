# test_hpm.S: hpm counters count the right events
# results at 0x400 + 4*n, DONE marker at [60]
# each block saves mhpmcounter3..10 to [b+0..b+7]
#
# round 1: 3=load-use 4=div busy 5=ex hold 6=redirects
#          7=branches 8=flushed 9=loads 10=stores
# [0]  memory: 3 lw, 3 sw/sb
# [8]  load-use: 3 lw -> addi pairs
# [16] loop: bnez 5x, 4 taken
# [24] jal + ret
# [32] div then use
# [40] trap shadow: killed instrs don't count
# round 2: 3=traps 4=exceptions 5=mmu 6=flushed
# [48] ecall + timer irq
# [56] inhibit: 3..6 frozen -> 0
# [60] DONE

    .section .text
    .globl _start
    .equ RESULTS, 0x400
    .equ BUF, 0x800

# zero 3..10 while frozen, then unfreeze
    .macro START
    csrw mcountinhibit, x30
    jal ra, clear
    csrw mcountinhibit, x0
    nop                         # next instr is in EX
    nop                         # while unfreeze is in MEM
    .endm

# freeze, store 3..10 at [n..n+7]
    .macro SAVE slot
    csrw mcountinhibit, x30
    addi a0, x31, \slot*4
    jal ra, save
    .endm

_start:
    li x31, RESULTS
    li x30, -1                  # inhibit all
    li x29, BUF
    la t0, handler
    csrw mtvec, t0

    # round 1 events
    li t0, 1
    csrw mhpmevent3, t0         # load-use
    li t0, 2
    csrw mhpmevent4, t0         # div busy
    li t0, 3
    csrw mhpmevent5, t0         # ex hold
    li t0, 5
    csrw mhpmevent6, t0         # redirects
    li t0, 6
    csrw mhpmevent7, t0         # branches
    li t0, 7
    csrw mhpmevent8, t0         # flushed
    li t0, 8
    csrw mhpmevent9, t0         # loads
    li t0, 9
    csrw mhpmevent10, t0        # stores

    # [0] memory: no deps
    li t1, 0x11
    START
    sw t1, 0(x29)
    sw t1, 4(x29)
    sb t1, 8(x29)
    lw t2, 0(x29)
    lw t3, 4(x29)
    lw t4, 8(x29)
    nop
    nop
    SAVE 0

    # [8] load-use: 3 pairs
    START
    lw t1, 0(x29)
    addi t2, t1, 1
    lw t1, 4(x29)
    addi t2, t1, 1
    lw t1, 8(x29)
    addi t2, t1, 1
    nop
    nop
    SAVE 8

    # [16] loop: 5 bnez, 4 taken
    li t1, 5
    START
loop:
    addi t1, t1, -1
    bnez t1, loop
    nop
    nop
    SAVE 16

    # [24] jal + jalr
    START
    jal ra, sub1                # jal, then ret = jalr
    nop
    nop
    SAVE 24

    # [32] div then use
    li t1, 100
    li t2, 7
    START
    div t3, t1, t2
    addi t4, t3, 0              # waits on div
    nop
    nop
    SAVE 32

    # [40] trap shadow: lw, addi, bnez killed, then rerun
    li s2, 0x02004000           # mtimecmp
    li t0, 1 << 7
    csrs mie, t0                # MTIE
    START
    ecall                       # in MEM
    lw t1, 0(x29)               # EX: killed
    addi t2, t1, 1              # ID: stall killed
    ecall
    bnez x31, 1f                # EX: redirect killed
1:
    sw x0, 4(s2)
    sw x0, 0(s2)                # mtimecmp = 0: irq pending
    csrsi mstatus, 8            # MIE
    beqz x0, 2f                 # irq taken on this, not retired
2:
    sw x0, 4(s2)                # irq pending again
    lw t1, 0(x29)               # irq taken on this, not retired
    nop
    nop
    SAVE 40
    csrci mstatus, 8

    # round 2 events
    li t0, 10
    csrw mhpmevent3, t0         # traps
    li t0, 11
    csrw mhpmevent4, t0         # exceptions
    li t0, 4
    csrw mhpmevent5, t0         # mmu stall
    li t0, 7
    csrw mhpmevent6, t0         # flushed

    # [48] ecall + timer irq: 2 traps, 1 exception
    START
    ecall
    sw x0, 4(s2)
    sw x0, 0(s2)                # mtimecmp = 0: irq pending
    csrsi mstatus, 8            # MIE: irq taken here
    nop
    nop
    SAVE 48
    csrci mstatus, 8

    # [56] inhibit: 3..10 frozen, nothing counts
    li t0, 0x7f8                # bits 3..10
    START
    csrw mcountinhibit, t0
    lw t1, 0(x29)
    addi t2, t1, 1
    ecall
    csrw mcountinhibit, x30
    csrr t0, mhpmcounter3
    sw t0, 224(x31)
    csrr t0, mhpmcounter4
    sw t0, 228(x31)
    csrr t0, mhpmcounter5
    sw t0, 232(x31)
    csrr t0, mhpmcounter6
    sw t0, 236(x31)

    # [60] DONE
    li t0, 0xD0E0000D
    sw t0, 240(x31)
    j end

sub1:
    ret

clear:
    csrw mhpmcounter3, x0
    csrw mhpmcounter4, x0
    csrw mhpmcounter5, x0
    csrw mhpmcounter6, x0
    csrw mhpmcounter7, x0
    csrw mhpmcounter8, x0
    csrw mhpmcounter9, x0
    csrw mhpmcounter10, x0
    ret

save:                           # a0 = where
    csrr t0, mhpmcounter3
    sw t0, 0(a0)
    csrr t0, mhpmcounter4
    sw t0, 4(a0)
    csrr t0, mhpmcounter5
    sw t0, 8(a0)
    csrr t0, mhpmcounter6
    sw t0, 12(a0)
    csrr t0, mhpmcounter7
    sw t0, 16(a0)
    csrr t0, mhpmcounter8
    sw t0, 20(a0)
    csrr t0, mhpmcounter9
    sw t0, 24(a0)
    csrr t0, mhpmcounter10
    sw t0, 28(a0)
    ret

    .align 2
handler:
    csrr s1, mcause
    nop                         # no csr-use stall
    nop
    bltz s1, irq
    csrr s1, mepc
    nop                         # no csr-use stall
    nop
    addi s1, s1, 4              # skip ecall
    csrw mepc, s1
    mret
irq:
    li s1, -1
    sw s1, 4(s2)                # mtimecmp hi = max: clears MTIP
    mret

end: j end                      # last: no fetch past code
