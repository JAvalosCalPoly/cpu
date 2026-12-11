# test_m2.S: M1/M2 split: hazards, forwarding, dtlb miss in M2
# results at 0x400 + 4*n, DONE marker at [60]
# [0..9]  M mode: load/csr/mul use at distance 1 and 2, forward paths
# [10..19] S mode: dtlb miss in M2 with mul/store/amo/lr/sc behind it
    .section .text
    .globl _start
    .equ RESULTS, 0x400
    .equ ROOT, 0x2000            # root table
    .equ L0, 0x3000              # level-0 table
    .equ KRW, 0xC7               # D A W R V
    .equ KRWX, 0xCF              # D A X W R V
    .equ PTR, 0x01               # next table

_start:
    li x31, RESULTS
    li s0, 0x1000                # data
    li t0, 40
    sw t0, 0(s0)
    li t0, 7
    sw t0, 4(s0)

    # [0] load-use, distance 1
    lw t1, 0(s0)
    addi t2, t1, 1
    sw t2, 0(x31)                # 41
    # [1] load-use, distance 2
    lw t1, 4(s0)
    nop
    addi t2, t1, 2
    sw t2, 4(x31)                # 9
    # [2] csr-use, distance 1
    li t0, 0x55
    csrw mscratch, t0
    csrr t1, mscratch
    addi t2, t1, 1
    sw t2, 8(x31)                # 0x56
    # [3] csr-use, distance 2
    csrr t1, mscratch
    nop
    addi t2, t1, 2
    sw t2, 12(x31)               # 0x57
    # [4] mul-use, distance 1
    li t3, 6
    li t4, 7
    mul t1, t3, t4
    addi t2, t1, 1
    sw t2, 16(x31)               # 43
    # [5] mul-use, distance 2 (from M2)
    mul t1, t3, t4
    nop
    addi t2, t1, 2
    sw t2, 20(x31)               # 44
    # [6] alu forward from M1, M2, WB in one chain
    li t1, 1
    addi t2, t1, 1               # M1 -> 2
    addi t3, t1, 2               # M2 -> 3
    addi t4, t1, 3               # WB -> 4
    add t5, t2, t3
    add t5, t5, t4
    sw t5, 24(x31)               # 9
    # [7] load then store of it (store data via forward)
    lw t1, 0(s0)
    sw t1, 28(x31)               # 40
    # [8] jal link used right away
    jal t1, 1f
1:  addi t2, t1, 0
    la t3, 1b
    sub t2, t2, t3
    sw t2, 32(x31)               # 0
    # [9] div-use behind a load
    li t3, 100
    li t4, 7
    lw t5, 4(s0)                # 7
    div t1, t3, t5
    addi t2, t1, 0
    sw t2, 36(x31)               # 14

    # page tables: identity 0..0x3fff, VA 0x4000..0x7000 -> PA 0x1000
    li t0, ROOT
    li t1, (L0 >> 12 << 10) | PTR
    sw t1, 0(t0)
    li t0, L0
    li t1, (0 << 10) | KRWX
    sw t1, 0(t0)
    li t1, (1 << 10) | KRW
    sw t1, 4(t0)
    li t1, (2 << 10) | KRW
    sw t1, 8(t0)
    li t1, (3 << 10) | KRW
    sw t1, 12(t0)
    li t1, (1 << 10) | KRW
    sw t1, 20(t0)                # 0x5000
    sw t1, 24(t0)                # 0x6000
    sw t1, 28(t0)                # 0x7000
    sw t1, 16(t0)                # 0x4000
    la t0, m_handler
    csrw mtvec, t0
    li t0, 0x80000000 | (ROOT >> 12)
    csrw satp, t0
    li t0, 1 << 11               # MPP = S
    csrw mstatus, t0
    la t0, s_code
    csrw mepc, t0
    mret

s_code:
    li t3, 6
    li t4, 7
    # [10] miss load, mul held in M1, then use
    sfence.vma x0, x0
    li a0, 0x5000
    li a2, 100
    li a3, 3
    lw t1, 0(a0)                 # miss: walk in M2
    mul t2, t3, t4               # waits in M1
    sub a4, a2, a3               # in EX meanwhile, other operands
    nop
    add t5, t1, t2
    sw t5, 40(x31)               # 40 + 42 = 82
    # [11] miss store, store behind it
    sfence.vma x0, x0
    li a0, 0x6000
    li t1, 0x111
    li t2, 0x222
    sw t1, 8(a0)                 # miss
    sw t2, 12(a0)                # waits in M1
    lw t3, 8(s0)
    lw t4, 12(s0)
    add t5, t3, t4
    sw t5, 44(x31)               # 0x333
    # [12] amo with a miss
    sfence.vma x0, x0
    li a0, 0x7000
    li t1, 5
    amoadd.w t2, t1, (a0)        # old 40, mem 45
    addi t2, t2, 1
    sw t2, 48(x31)               # 41
    # [13] amo result in memory
    lw t3, 0(s0)
    sw t3, 52(x31)               # 45
    # [14] lr miss, sc ok
    sfence.vma x0, x0
    li a0, 0x5004
    lr.w t1, (a0)                # 7
    addi t1, t1, 1
    sc.w t2, t1, (a0)            # 0 = ok
    sw t2, 56(x31)               # 0
    # [15] sc wrote 8
    lw t3, 4(s0)
    sw t3, 60(x31)               # 8
    # [16] sc misses on a new alias: same pa, ok
    lr.w t1, (a0)
    li a1, 0x4004                # not in dtlb yet
    sc.w t2, t1, (a1)            # miss, same pa
    sw t2, 64(x31)               # 0
    # [17] load miss right before a branch on it
    sfence.vma x0, x0
    li a0, 0x7000
    li t5, 1
    lw t1, 0(a0)                 # 45
    bnez t1, 2f
    li t5, 0
2:  sw t5, 68(x31)               # 1
    ecall

m_handler:
    li t0, 0xD0E0000D
    sw t0, 240(x31)
end: j end
