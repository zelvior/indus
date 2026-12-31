function step(x) { return x + 1; }
let i = 0;
while (i < 4000000) i = step(i);
console.log(i);
