a = [0] * 1024
def fill(n):
    for i in range(n):
        x = i * 37
        a[i] = x - (x // 101) * 101
def sort(n):
    for _ in range(12000):
        for i in range(n - 1):
            if a[i] > a[i + 1]:
                a[i], a[i + 1] = a[i + 1], a[i]
def checksum(n):
    s = 0
    for i in range(n):
        s = s + a[i] * i
    return s
fill(1024); sort(1024); print(checksum(1024))
