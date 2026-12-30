# Improvement batch

- [x] Enemy intent telegraphs and UI/3D presentation
- [x] 3D click-to-move route preview, fixed camera distance, smoother wall occlusion
- [x] Cursed-gear trade-offs and a second hireling slot at high levels
- [x] Save backups, multiple slots, corruption recovery
- [x] Accessibility: text scaling, contrast, remappable controls, reduced motion, onboarding
- [x] Multi-phase bosses and additional floor events
- [x] Automated balance reports across classes and difficulties (`tests/balance.tscn`, 54-run report regenerated)

Verified 2026-12-30: sim x3, smoke, save_safety, accessibility, view3dnavtest,
view3dtest, soak, modeltest, animmtest, menutest, and boot all report zero
assertion failures. Balance report regenerated for 54 deterministic runs.
Headless Godot skips `_draw()`; 3D tests also emit dummy-renderer shutdown
leak diagnostics despite zero assertion failures.

- [x] Graphics upgrade: Blender material pass for all 77 GLBs, 3D lighting and
  torch shadows, smoother wall fading, procedural icon/particle polish,
  biome vignettes and palette.

Verified 2026-12-30: sim, menutest, modeltest (77 files), view3dnavtest,
view3dtest, animmtest, smoke and boot report zero assertion failures. `capture.tscn`
produced the visual review shots in `/tmp/opencode/`; GLB node transforms match
the pre-upgrade exports.

- [x] Higher-detail models: three-segment bevels on all 77 GLBs, increasing
  exported geometry from 11,046 to 184,064 triangles while preserving node
  transforms. Mesh bounds change slightly because of the bevels.

Verified 2026-12-30: modeltest (77 files), view3dnavtest, view3dtest, animmtest,
smoke and boot report zero assertion failures. `capture.tscn` generated the
final visual review shots in `/tmp/opencode/`.

- [x] Blender animation pass: saved the animated kit and verified Godot model and boot checks.
