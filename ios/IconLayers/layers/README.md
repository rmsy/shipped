# Shipped — App Icon: layered assets

Each SVG contains **only** its named element on a transparent canvas, sized 1024×1024.
Stack them in Icon Composer in this order (bottom → top) for parallax control.

## Minimum split (2 layers)

1. `Background-light.svg` or `Background-dark.svg` — solid fill, no squircle
2. `Grid-light.svg` or `Grid-dark.svg` — all 16 squares, transparent background

## Full split (6 layers — per-intensity parallax)

1. `Background-{light|dark}.svg`
2. `Grid-L0-empty-{light|dark}.svg` — the faintest corner cells
3. `Grid-L1.svg` — lightest green (#9be9a8)
4. `Grid-L2.svg` — mid-light (#40c463)
5. `Grid-L3.svg` — mid-dark (#30a14e)
6. `Grid-L4.svg` — darkest (#216e39)

In Icon Composer, assign progressively larger parallax offsets to higher
levels so the "brighter commits" feel closer — gives the icon a subtle depth.

## Notes

- All layers share the same 1024×1024 viewBox, so they align when stacked.
- Background is full-bleed (no rounded corners) — iOS applies the squircle mask.
- Cell geometry: pad 16%, 4×4 grid, gap 6%, corner radius 22% of cell.
