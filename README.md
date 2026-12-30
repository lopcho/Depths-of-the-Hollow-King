# Depths of the Hollow King

A turn-based roguelike descent, made in Godot 4.8. Fifteen depths, six classes,
three difficulties, endless New Game+ — and a Hollow King waiting at the bottom.
Bump into monsters to attack, stand on the stairs and step off to descend. Every
level-up offers a choice of three perks; death ends the run.

## Run it

```
cd Depths-of-the-Hollow-King
godot .
```

Any Godot 4.5+ works; the project is plain GDScript with no addons. On a phone-
like screen the game shows a touch d-pad and action buttons automatically.

## Controls

| Action | Keys |
|---|---|
| Move / attack | Arrows or WASD (diagonals: 7 9 1 3 / U O N M), or click/tap a tile |
| Wait a turn | `.` or Space |
| Ability | `Q` or `E`, or the button |
| Second ability | `R`, or the smaller button |
| Third ability | `T`, or the button above |
| Interact / trade / read | `F` or Enter |
| Inventory | `I` or Tab |
| Pause / save / music | `ESC`, then `S` saves and quits, `M` toggles music; `REMAP KEYS` opens binding editor |
| Help | `H` |
| Fullscreen | `F11` |
| 3D view | `F3` — the dungeon in low-poly 3D (same run, different lens) |
| Gamepad | d-pad/stick move · A wait · B inventory/cancel · X ability · Y trade · Right Shoulder second ability · Start pause |

Hover any item — in your pack or a merchant's wares — to read what it does.
The pause menu also offers text scaling, high contrast, colorblind-safe bars,
reduced motion, screen-shake control, and persistent key rebinding. The first
run shows a short non-modal onboarding hint; `H` opens the full guide.

## What is in the dark

- Six classes with three abilities each; perks at every level, plus a
  talent tree at levels 5, 10 and 15 and a class ultimate that awakens at
  level 20; five boss relics.
- Eight equipment slots (weapon, armor, helm, gloves, pants, boots, amulet,
  ring): boots grip the ice, three sets pay 2pc/3pc bonuses, and uniques
  fall only from bosses.
- Merchants, wandering dealers (some cursed), fairy blessings, caches, watch
  runes, bounties with chains, and two hireling mercenary slots (the second
  unlocks at hero level 6). Cursed gear shows its stat trade-offs in tooltips.
- Enemy intent telegraphs and multi-phase bosses; floor modifiers, lore tablets,
  mimics, wishing wells, Echo Shards, lava, sliding ice, vaults, and shrines.
- Daily and weekly seeded challenges; achievements; a bestiary with slayer
  ranks; three save slots with atomic writes, backups, and corruption recovery;
  New Game+ past the final depth.
- Full game feel pass: smoothed motion, lunges, particles, hurt flashes,
  crit hit-stop, corpse dissolves, biome colour grading, a stairs beacon,
  boss banners, low-health heartbeat vignette, themed UI with tooltips.
- The optional 3D mirror adds click-to-move route markers, a fixed orbit distance
  near walls, readable three-block south-wall fading, persistent hero facing,
  and real torch shadows.

## Tests

```
for i in 1 2 3; do godot --headless res://tests/sim.tscn; done   # mechanics + fuzz
godot --headless res://tests/smoke.tscn                          # UI paths headless
godot --headless res://tests/soak.tscn                           # 4000 frames of play
godot --headless res://tests/save_safety.tscn                    # slots/backups/recovery
godot --headless res://tests/accessibility.tscn                  # settings/bindings
godot --headless res://tests/view3dnavtest.tscn                  # picking/routes/camera
godot --headless res://tests/view3dtest.tscn                     # 3D content mirror
godot --headless res://tests/animmtest.tscn                      # actor animation
godot --headless res://tests/modeltest.tscn                      # 3D model inventory
godot --headless res://tests/menutest.tscn                       # menus/tooltips/help
godot --headless --quit-after 12 .                               # boot check
```

Each prints `fails=0` / `SOAK DONE` and no `SCRIPT ERROR`.

For a balance diagnostic, run `godot --headless res://tests/balance.tscn`.
A deterministic stair-seeking bot plays every class on every difficulty,
using ready abilities and healing items, and writes `user://balance_report.json`
with per-run results and aggregate win rates, average depth, and average turns.
It is a report, not a pass/fail test.

`tests/capture.tscn` (display only) screenshots every screen to /tmp for
visual review; it is not part of the test set.

## Credits

- Tiles and characters: Kenney, CC0 (Tiny Dungeon, Roguelike Characters base).
- Fonts: Press Start 2P, VT323, Silkscreen — SIL Open Font License.
- Sound effects and music: synthesized for this project (the WAVs ship in
  `assets/`; the generator scripts are not bundled). No third-party audio.
- Window icon: generated pixel art, cleaned and resized in-repo.
