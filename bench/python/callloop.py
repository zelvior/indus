def step(x):
    return x + 1

i = 0
while i < 4000000:
    i = step(i)
print(i)
