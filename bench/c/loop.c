#include <stdio.h>
int main(void) {
    int i = 1, s = 0;
    while (i <= 20000000) {
        s = s + i;
        if (s > 1000000000) s = s - 1000000000;
        i = i + 1;
    }
    printf("%d\n", s);
    return 0;
}
