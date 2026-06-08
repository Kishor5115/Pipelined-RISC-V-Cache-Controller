// Array Sum (C reference)
// sum array[i] for i=0..255, where array[i] = i + 1

#include <stdint.h>

int main(void) {
    int32_t sum = 0;
    int32_t i = 0;
    int32_t limit = 256;
    int32_t base = 0;
    int32_t *mem = (int32_t *)base;

    for (i = 0; i < limit; i++) {
        sum += mem[i];
    }

    // Expected sum of 1..256 = 32896
    return (sum == 32896) ? 0 : 1;
}
