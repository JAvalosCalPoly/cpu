// echo_plic: echo driven by the uart rx interrupt through the plic
// main just waits, the handler does all the work, ctrl-D (0x04) ends it

#define UART    ((volatile unsigned *)0x10000000)
#define TX      0           // write a byte
#define RX      1           // read a byte (pops)
#define STATUS  2           // bit 0 tx_busy, bit 1 rx_valid

#define PLIC_PRIO1  (*(volatile unsigned *)0x0C000004)
#define PLIC_EN0    (*(volatile unsigned *)0x0C002000)
#define PLIC_TH0    (*(volatile unsigned *)0x0C200000)
#define PLIC_CC0    (*(volatile unsigned *)0x0C200004)

#define RESULT  ((volatile unsigned *)0x400)

static volatile unsigned irqs;      // external interrupts taken
static volatile unsigned done;      // ctrl-D seen

static void putc(char c) {
    while (UART[STATUS] & 1) ;      // wait tx_busy
    UART[TX] = c;
}

__attribute__((interrupt("machine")))
static void trap(void) {
    unsigned cause;
    asm volatile("csrr %0, mcause" : "=r"(cause));
    if (cause != 0x8000000B) return;    // only external

    unsigned id = PLIC_CC0;             // claim
    if (id == 1) {
        while (UART[STATUS] & 2) {      // drain rx
            char c = UART[RX];          // pops
            if (c == 4) done = 1;       // ctrl-D
            else putc(c);
        }
    }
    PLIC_CC0 = id;                      // complete
    irqs++;
}

int main(void) {
    asm volatile("csrw mtvec, %0" :: "r"(trap));
    PLIC_PRIO1 = 1;                     // uart prio 1
    PLIC_EN0   = 1 << 1;                // ctx0 takes src 1
    PLIC_TH0   = 0;
    asm volatile("csrs mie, %0" :: "r"(1 << 11));    // MEIE
    asm volatile("csrs mstatus, %0" :: "r"(1 << 3)); // MIE

    while (!done) ;                     // handler does it all

    asm volatile("csrc mstatus, %0" :: "r"(1 << 3)); // interrupts off
    RESULT[1] = irqs;
    RESULT[0] = 0xD0E0000D;             // DONE
    return 0;
}
