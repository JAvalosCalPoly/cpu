# test_fencei.S: self-modifying code + fence.i
# results at 0x400 + 4*n, DONE marker at [60]
#
# [0] patch + fence.i, fall-through       -> 42
# [1] patch inline slot 3x + fence.i, sum -> 6 (stale: 3)
# [2] patch, no fence.i (stale)           -> 1 (old instr)
# [60] DONE

    .section .text
    .globl _start
    .equ RESULTS, 0x400

_start:
    li x31, RESULTS

    # [0]
    la t1, tmpl_42
    lw t0, 0(t1)                # new instr word
    la t1, patch0
    sw t0, 0(t1)                # patch
    fence.i
patch0:
    addi a0, x0, 1              # old: overwritten
    sw a0, 0(x31)

    # [1]
    li s0, 0                    # sum
    li s1, 1                    # i
    li s3, 3                    # last i
    la t1, tmpl_0
    lw s2, 0(t1)                # addi a0, x0, 0
    la t2, slot1
loop:
    slli t0, s1, 20             # imm = i
    add t0, t0, s2
    sw t0, 0(t2)                # patch
    fence.i
slot1:
    addi a0, x0, 0              # patched each pass
    add s0, s0, a0
    addi s1, s1, 1
    ble s1, s3, loop
    sw s0, 4(x31)

    # [2]
    la t1, tmpl_42
    lw t0, 0(t1)
    la t1, patch2
    sw t0, 0(t1)                # patch, no fence.i
patch2:
    addi a0, x0, 1              # old: runs stale
    sw a0, 8(x31)

    # DONE
    li t0, 0xD0E0000D
    sw t0, 240(x31)
done:
    j done

tmpl_42:                        # never run, read as data
    addi a0, x0, 42
tmpl_0:
    addi a0, x0, 0
