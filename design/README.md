# OptiBook design

A copy of the redesign canvas, "OptiBook — Premium Redesign", downloaded from claude.ai on 9 December 2026.

## The chosen logo

Twin lens 5, "Soft square", in Ink & gold: white soft-square spectacles on the black tile, with a gold gleam on the left lens. It's in `logos/chosen/`:
- `optibook-icon.svg`: the app icon.
- `optibook-icon-1024.png`: the app icon at 1024 px.
- `optibook-mark.svg`: the mark alone, for light backgrounds.

The Android launcher icons and launch-screen images in `app/android/app/src/main/res/` are drawn from it.

## What's here

- `logos/`: the logo options as plain SVG files that open anywhere.
  - `optibook-*.svg`: the first four directions (twin lens, open register, lens O, iris).
  - `twin-lens/`: the nine twin-lens variations.
  - Each comes in three files: `-ink` (on the black tile), `-sapphire` (on the blue tile) and `-mark` (the symbol alone).
- `canvas/`: every board on the canvas (`*.dc.html`), the canvas layout (`canvas.json`) and its images (`assets/`).
  - The boards only render inside the claude.ai design canvas: kept here as a backup of the designs, not to open in a browser.
  - `assets/neworder-current.png` is the long screenshot of the old New order screen, kept for comparison.

The live canvas, which can be viewed and edited, stays on claude.ai. Download it again to refresh this copy.
