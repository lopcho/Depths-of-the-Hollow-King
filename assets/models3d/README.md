# Low-poly 3D kit (for a future 3D conversion)

Blocky, flat-shaded models made in Blender 5.3 to mirror the 2D game's cast,
props and tiles — a starting point if the game ever moves to 3D. They are not
used by the game yet; the 2D renderer ignores this folder.

## Conventions

- **Scale:** 1 Blender unit = 1 game tile (the 16 px tile). A wall is 1×1×1,
  a floor slab 1×1×0.12, a human ~0.95 tall, `boss_knight` ~1.2 (the game
  draws bosses at 2× — scale on use).
- **Origin:** every model is centred on X/Y with its feet/base on Z = 0, so
  it drops straight onto a tile.
- **Facing:** characters face −Y in Blender (toward the camera in a top-down
  view). After the glTF import that is +Z in Godot, so `view3d.gd` places
  them with a π yaw to face the camera; it turns a wanted direction with
  `atan2(dir.x, dir.z)`.
- **Style:** flat shading, 6–10 sided cylinders/cones, icospheres at
  subdivision 1, one material per colour block, palette taken from the
  Kenney Tiny Dungeon tiles the 2D game uses. Emissive materials: torch
  flame, shrine gem, tablet runes, mage staff gem, fairy, wraith gem.
  Translucent: wraith robe, potion glass, fairy wings (alpha on the
  Principled BSDF). The headline models (heroes, common foes, bosses,
  props, items, tiles) carry a detail pass: belts and buckles, shoulder
  pads, faces and eyes, tusks, ribs, wing membranes, brick courses,
  corner chips, hoops, prongs and seals — 320 materials across the kit.

## The models (77)

| Group | Files |
|---|---|
| Tiles | `tile_floor`, `tile_wall`, `tile_door`, `tile_stairs` |
| Biome tiles | `tile_floor_<biome>` + `tile_wall_<biome>` for prison, rust, crypt, frost, verdant, dark, bone, infernal (16) |
| Props | `prop_chest`, `prop_barrel`, `prop_torch`, `prop_shrine`, `prop_tablet` |
| Biome litter | `prop_pebbles`, `prop_bones`, `prop_crystals`, `prop_moss`, `prop_embers` — scattered on the floor by `view3d.gd`, one kind per biome |
| Heroes | `char_warrior`, `char_mage`, `char_rogue`, `char_cleric`, `char_ranger`, `char_monk` |
| Foes | `mon_rat`, `mon_slime`, `mon_bat`, `mon_spider`, `mon_crab`, `mon_skeleton`, `mon_ghost`, `mon_archer`, `mon_orc`, `mon_imp`, `mon_zombie`, `mon_wraith`, `mon_golem`, `mon_hound`, `mon_lich`, `mon_warden`, `mon_sentinel`, `mon_ogre`, `mon_delver`, `mon_shrieker`, `mon_spitter`, `mon_mimic`, `mon_herald`, `mon_goblin` |
| Bosses | `boss_knight` (Iron Jailer), `boss_slime_king`, `boss_orc_warlord`, `boss_ghost_lord` |
| Items | `item_sword`, `item_potion`, `item_ring`, `item_gold`, `item_scroll`, `item_shield` |
| NPCs | `npc_merchant`, `npc_fairy` |
| Hirelings | `hire_war_hound`, `hire_sellsword`, `hire_apprentice`, `hire_gravedigger`, `hire_charmer` |

Each has a `.glb` (binary glTF 2.0, materials included). The Blender sources
live in `.source/`: `hollowking_kit.blend` is the original kit, and
`hollowking_kit_animated.blend` contains the idle and hero walk/attack
animations. The leading dot keeps Godot's scanner away from them, which matters:
a `.blend` inside the scanned tree makes the headless editor import abort for
the whole folder (see below).

## Checking the kit in Godot

`godot --headless res://tests/modeltest.tscn` loads every `.glb`, instantiates
it and counts meshes and materials; it fails on any file that will not load.
Before first use, the folder must be imported once:
`godot --headless --editor --quit` (with no `.blend` in the tree).

## In the game

`F3` in a run flips to `scripts/view3d.gd`, which draws the dungeon with this
kit: MultiMesh slabs for explored floor and walls (lit vs dim, biome-tinted),
pooled instances for specials, foes, items and litter. The hero faces the way
it last walked, foes and hirelings face the hero, everything else stands at
the default rotation (models face the camera as built). Right-drag orbits the
camera, the wheel zooms; the view glides between turns and the carried torch
flickers above the hero. Wall cells the camera-to-hero sightline passes
through are dropped from the MultiMeshes, so a wall at the hero's feet never
hides the corridor behind him; dead foes (`alive: false`, which the 2D view
fades as corpses) are never placed. Beyond the dungeon's edge a vertex-coloured
gradient dome (abyss, plum horizon, near-black zenith) replaces flat black.
Units that move (hero, foes, hireling, fairy) are animated actors: they glide
between tiles with a hop, idle by their kind (flyers hover, slimes squash,
humanoids breathe, bosses breathe slowly), lunge along the game's melee
blows, punch when wounded, and a slain foe flattens and sinks before it is
freed. Every visible foe carries a health bar overhead: one small mesh per
bar (a dark plate plus a left-anchored green/amber/red fill in a single
surface, so the fill always draws over the plate), unshaded, unfogged and
camera-aligned, resized each turn and hidden on death.
`tests/view3dtest.tscn` checks the toggle headless and
`tests/animmtest.tscn` the glide, the idle bob and the death sink.

## Editing / re-exporting

Open `.source/hollowking_kit_animated.blend` in Blender. Every model is a single joined mesh
named after its file. To re-export one: select it,
`File → Export → glTF 2.0 (.glb)`, tick *Limit to Selected Objects*.
The models were built procedurally (primitives + joins), so new ones should
follow the same recipe: boxes/cylinders/cones/icospheres, flat shading,
palette materials, origin at the feet.