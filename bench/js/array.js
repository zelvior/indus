const a = new Array(1024).fill(0);
function fill(n) { for (let i = 0; i < n; i++) { const x = i * 37; a[i] = x - Math.trunc(x / 101) * 101; } }
function sort(n) {
  for (let pass = 0; pass < 12000; pass++)
    for (let i = 0; i < n - 1; i++)
      if (a[i] > a[i + 1]) { const t = a[i]; a[i] = a[i + 1]; a[i + 1] = t; }
}
function checksum(n) { let s = 0; for (let i = 0; i < n; i++) s = s + a[i] * i; return s; }
fill(1024); sort(1024); console.log(checksum(1024));
