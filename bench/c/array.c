#include <stdio.h>
static int a[1024];
static void fill(int n) {
    for (int i = 0; i < n; i++) { int x = i * 37; a[i] = x - (x / 101) * 101; }
}
static void sort(int n) {
    for (int pass = 0; pass < 12000; pass++)
        for (int i = 0; i < n - 1; i++)
            if (a[i] > a[i + 1]) { int t = a[i]; a[i] = a[i + 1]; a[i + 1] = t; }
}
static int checksum(int n) {
    int s = 0;
    for (int i = 0; i < n; i++) s = s + a[i] * i;
    return s;
}
int main(void) { fill(1024); sort(1024); printf("%d\n", checksum(1024)); return 0; }
