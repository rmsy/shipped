# Shipped — App Icon: layered assets

Each SVG contains **only** its named element on a transparent canvas, sized 1024×1024.
Stack them in Icon Composer in this order (bottom → top) for parallax control.

## Minimum split (2 layers)

1. `Background-light.svg` (orange) or `Background-dark.svg` (black) — solid fill,
   no squircle
2. `Grid-light.svg` (white cells) or `Grid-dark.svg` (orange cells) — all 16
   squares, transparent background

## Full split (6 layers — per-intensity parallax)

1. `Background-{light|dark}.svg`
2. `Grid-L0-empty-{light|dark}.svg` — the faintest corner cells
3. `Grid-L1.svg` — faintest level
4. `Grid-L2.svg` — mid-low
5. `Grid-L3.svg` — mid-high
6. `Grid-L4.svg` — strongest level

The per-level SVGs carry the light-appearance colours. `ios/Icon.icon/icon.json`
sets each layer's colour per appearance, so the same four files serve both.

## Colours

The brand orange is `#FF9500`. Each level mixes towards the strongest colour by
40%, 60%, 80% and 100%, so the levels read like the commit graph's intensities.

| Level | Light: white on orange `#FF9500` | Dark: orange on black `#000000` |
| ----- | -------------------------------- | ------------------------------- |
| L1    | `#FFBF66`                        | `#663C00`                       |
| L2    | `#FFD599`                        | `#995900`                       |
| L3    | `#FFEACC`                        | `#CC7700`                       |
| L4    | `#FFFFFF`                        | `#FF9500`                       |

Tinted appearance is left automatic.

In Icon Composer, assign progressively larger parallax offsets to higher
levels so the "brighter commits" feel closer — gives the icon a subtle depth.

## Notes

- All layers share the same 1024×1024 viewBox, so they align when stacked.
- Background is full-bleed (no rounded corners) — iOS applies the squircle mask.
- Cell geometry: pad 16%, 4×4 grid, gap 6%, corner radius 22% of cell.
