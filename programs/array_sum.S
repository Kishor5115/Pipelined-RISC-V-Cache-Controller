// Array Sum (RV32I assembly reference)
// sum array[i] for i=0..255, where array[i] = i + 1

// x1 = sum
// x2 = i
// x3 = limit (256)
// x4 = base (0)
// x5 = i*4
// x6 = addr
// x7 = value

    addi x1, x0, 0       // sum = 0
    addi x2, x0, 0       // i = 0
    addi x3, x0, 256     // limit = 256
    addi x4, x0, 0       // base = 0

loop:
    slli x5, x2, 2       // x5 = i*4
    add  x6, x4, x5      // x6 = addr
    lw   x7, 0(x6)       // x7 = mem[i]
    add  x1, x1, x7      // sum += x7
    addi x2, x2, 1       // i++
    blt  x2, x3, loop    // if i < 256, loop

    nop
