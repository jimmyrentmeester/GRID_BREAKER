# Achievement pictures

49 pictures of 1024×1024 (opaque JPEG, RGB), one per achievement: `<id>.jpg` belongs to `nl.gridbreaker.ach.<id>`.
Everything App Store Connect asks for (points, hidden, title, both descriptions, picture) is in
`docs/release/2.0/achievements.json`.

- The list lives in `App/GRID_BREAKER/Core/Models/Charge.swift`. After a change there, run
  `node scripts/badges/badges.mjs`: it writes these pictures, the small copies in the app and the JSON.
- `_preview.jpg` is an overview. Do not upload it.
- Thirteen ids are live since v1.3. Their id and points can never change, and an achievement that has been live can only be
  archived, not deleted. An archived one still counts toward the 1,000 points.
- A colour per chapter, a ring per severity: plain for petty, double for serious, gold with ticks for federal.
