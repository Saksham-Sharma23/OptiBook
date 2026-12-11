# Changelog

What changed in each OptiBook release, in the shop's terms. Newest first.

## v1.1.0 (11 Dec 2026)

### New
- **Order lenses from the wholesaler** (order page): the power written the way stock lenses are labelled (SPH and CYL of the same sign), cross powers flagged, and the axis to fit at when a lens is transposed. Sent on WhatsApp (pick the supplier's chat) or copied; With ADD, Reading or Distance lenses. The power calculator shows the same "Order from supplier as" card. (T-002)
- **Faster, clearer power entry**: big Minus / Plus buttons in their own colours, SPH in tabs of 0–6 / 7–13 / 14–20 so nothing scrolls, and an empty box starts on the other eye's sign. (T-003)
- **AXIS on a protractor dial**: drag to any degree, fine-tune with −5 −1 +1 +5, or type it in the same box; one-tap 5° picks and "Same / Mirror" of the other eye set the dial; only **Use** saves it. (T-005)

### Changed
- On a new order, the terms under "On the bill" start switched off; switch on the ones that apply. Saved orders keep theirs. (T-004)

### Fixed
- "Updating older records wasn't saved: the cloud refused it" on every start: older records are now upgraded in small batches, and a refused upgrade is not re-sent again and again (it was re-reading the same records). (T-007)
- Scan Rx read a cylinder written alone (`-0.50 DC x 180`, `+1.50 x 45`) as a sphere and dropped the axis; it now fills CYL and AXIS on a plano sphere. (T-001)
