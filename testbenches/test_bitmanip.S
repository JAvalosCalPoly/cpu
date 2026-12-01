    .text
    .globl _start
_start:
    li   x31, 0x400

    # --- Zba ---
    li   t0, 5
    li   t1, 100
    sh2add t2, t0, t1   # 5*4 + 100 = 120
    sw   t2, 0(x31)     # [0]

    # --- Zbb: logic, min/max ---
    li   t0, -5
    li   t1, 3
    min  t2, t0, t1 # -5
    sw   t2, 4(x31)     # [1]
    maxu t2, t1, t0 # FFFFFFFB
    sw   t2, 8(x31)     # [2]
    andn t2, t0, t1 # FFFFFFF8
    sw   t2, 12(x31)    # [3]
    li   t3, 0x0F0F0F0F
    li   t4, 0x00FF00FF
    orn  t2, t3, t4 # 0x0F0F0F0F | 0xFF00FF00 = FF0FFF0F
    sw   t2, 16(x31)    # [4]
    xnor t2, t0, t1 # 00000007
    sw   t2, 20(x31)    # [5]
    # --- Zbb: count, bytes, rotate ---
    li   t0, 0x00F00000
    clz  t2, t0     # 00000008
    sw   t2, 24(x31)    # [6]
    ctz  t2, t0     # 00000014 (20)
    sw   t2, 28(x31)    # [7]
    cpop t2, t0     # 00000004
    sw   t2, 32(x31)    # [8]
    rev8 t2, t0     # 0000F000
    sw   t2, 36(x31)    # [9]
    orc.b t2, t0    # 00FF0000
    sw   t2, 40(x31)    # [10]
    li   t1, 0x12345680
    sext.b t2, t1   # FFFFFF80
    sw   t2, 44(x31)    # [11]
    li   t1, 0x12348001
    sext.h t2, t1   # FFFF8001
    sw   t2, 48(x31)    # [12]
    zext.h t2, t1   # 00008001
    sw   t2, 52(x31)    # [13]
    rori t2, t0, 4  # 000F0000
    sw   t2, 56(x31)    # [14]

    # --- Zbs ---
    # BSETI: set bit 5
    li   t0, 0x00000000
    bseti t2, t0, 5 # 0x00000020
    sw   t2, 60(x31)    # [15]

    # BCLRI: clear bit 7
    li   t0, 0xFFFFFFFF
    bclri t2, t0, 7 # 0xFFFFFF7F
    sw   t2, 64(x31)    # [16]

    # BINVI: invert bit 12
    li   t0, 0xFFFFFFFF
    binvi t2, t0, 12    # 0xFFFFEFFF
    sw   t2, 68(x31)    # [17]

    # BEXTI: extract bit 12
    li   t0, 0xFFFFEFFF
    bexti t2, t0, 12    # 0x00000000
    sw   t2, 72(x31)    # [18]
        # Register-based versions
    li   t0, 0x00000000
    li   t1, 5
    bset  t2, t0, t1    # 0x00000020
    sw    t2, 76(x31)   # [19]

    li   t0, 0xFFFFFFFF
    li   t1, 7
    bclr  t2, t0, t1    # 0xFFFFFF7F
    sw    t2, 80(x31)   # [20]

    li   t0, 0x00000000
    li   t1, 12
    binv  t2, t0, t1    # 0x00001000
    sw    t2, 84(x31)   # [21]

    li   t0, 0x00001000
    li   t1, 12
    bext  t2, t0, t1    # 0x00000001
    sw    t2, 88(x31)   # [22]

    # --- Zicond: branchless select (c ? a : b) ---
    li   t0, 11                # a
    li   t1, 22                # b
    li   t3, 1                 # c
    czero.eqz t4, t0, t3
    czero.nez t5, t1, t3
    or   t2, t4, t5            # 11
    sw   t2, 92(x31)           # [23]

    li   t3, 0                 # c = 0
    czero.eqz t4, t0, t3
    czero.nez t5, t1, t3
    or   t2, t4, t5            # 22
    sw   t2, 96(x31)           # [24]

    # --- forwarding chain: each uses the last ---
    li   t0, 0x12345678
    rev8 t0, t0                # 78563412
    rori t0, t0, 4             # 27856341
    cpop t0, t0                # 13
    sh1add t0, t0, t0          # 13*2 + 13 = 39
    sw   t0, 100(x31)          # [25]

    # --- bitmap allocator: first free slot ---
    li   t0, 0x0000FFFF        # slots 0-15 used
    not  t1, t0
    ctz  t2, t1                # free slot = 16
    bset t0, t0, t2            # mark it used
    sw   t2, 104(x31)          # [26]
    sw   t0, 108(x31)          # [27] 0001FFFF

    li   t0, 0xD0E0000D
    sw   t0, 240(x31)
end: j end
