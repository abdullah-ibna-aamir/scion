#include <stdio.h>

int main(int argc, char **argv) {
    int n = (argc > 1 ? 40 : 10);
    printf("HELLO ARM64 argc=%d result=%d fraction=%.2f\n", argc, n + 2, 1.25);
    fflush(stdout);
    return 37;
}
