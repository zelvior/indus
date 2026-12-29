<img src="../assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

# The Indus logo

The mark is a capital **I**: two tapered horizontal bars, joined by a pair of
mirrored bracket strokes. It is the project's logo everywhere — the README, every
document in `docs/`, `BENCHMARKS.md` — and it has no background: the files below
are transparent, so the shape takes the colour of whatever it sits on.

## Files

| file | what it is | use |
| --- | --- | --- |
| `assets/indus-logo.svg` | **the master file** — one `<path>`, no background, adapts to the colour scheme (`#111111` on light, `#ffffff` on dark) | where a single file has to work in both themes |
| `assets/indus-logo-black.svg` | same geometry, `#111111` | on light backgrounds — this is what the docs use |
| `assets/indus-logo-white.svg` | same geometry, `#ffffff` | on dark backgrounds |
| `assets/indus-logo.png` | 512×512, white, transparent | dark surfaces, slides, any raster slot |
| `assets/indus-logo-black.png` | 512×512, `#111111`, transparent | light surfaces |
| `assets/indus-logo-128.png`, `assets/indus-logo-black-128.png` | 128×128 pixels | icons, avatars |
| `assets/indus-mark-64.png`, `assets/indus-mark-black-64.png` | 64×64 pixels | favicons, tiny badges |

All six PNGs and all three SVGs are the *same* geometry: the PNGs were
rasterised from the vectors, so nothing drifts between them.

## Using it

```html
<!-- light and dark, one file -->
<img src="assets/indus-logo.svg" alt="Indus" width="120">

<!-- a fixed colour, with the mark on the right of a heading -->
<img src="assets/indus-logo-black.svg" alt="Indus" width="88" align="right">

<!-- GitHub READMEs: pick the variant that matches the reader's theme -->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/indus-logo-white.svg">
  <img src="assets/indus-logo-black.svg" alt="Indus" width="120">
</picture>
```

* **Clear space** — keep at least a quarter of the mark's height free on all four
  sides. The SVG's own canvas already includes the original padding, so do not
  crop it: `viewBox="0 0 1254 1254"` with the shape inset is the intended framing.
* **Minimum size** — 16 px for the 64-px favicon raster; the vectors hold down to
  about 12 px before the inner fillets blur into the strokes. Below that, use
  `indus-mark-64.png` or nothing.
* **Colour** — one colour only: `#111111` on light, `#ffffff` on dark. There is no
  second colour, no gradient and no outline in the mark. Do not fill it with a
  brand-adjacent hue and do not put it on a mid-grey.
* **Do not** stretch it (the canvas is square), rotate it, add a shadow, or place
  a box behind it — the transparent background is the point.

## How the SVG was made

The SVG is a trace of the project logo, not a redrawn approximation, and it is
meant to be pixel-identical to it:

1. The raster was reduced to a scalar field and its **0.5-coverage contour** was
   extracted with marching squares, with sub-pixel interpolation on every
   crossing — so a vertex lands where the edge actually is, not on a pixel
   boundary.
2. Each closed contour was simplified with Douglas–Peucker at a tolerance of
   0.3 px, which is below one screen pixel at any sane display size and leaves
   the curves (the inner fillets are quarter-circle-ish arcs) smooth.
3. The result is four sub-paths and 112 vertices in one `<path>`, emitted with two
   decimals of precision in the original 1254×1254 coordinate system, which is
   why the file is under 2 KB.

Checked against the original bitmap: **IoU 0.989**, mean absolute coverage error
**2.5 %** per pixel, with the residue concentrated in the anti-aliased edge band
itself — i.e. the vectors sit within about half a pixel of the raster along the
whole outline, which is the limit of what a thresholded bitmap can say. The PNGs
are rendered from these same polygons with 4×4 supersampling, so they agree with
the SVG by construction.
