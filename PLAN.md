# Improvement plan

Implement the requested batch in small, verified pieces:

1. Add enemy intent data and telegraphs in 2D and 3D.
2. Add 3D route preview, fixed-distance camera movement, and smoother wall fade.
3. Add cursed-gear trade-offs and a high-level second hireling slot.
4. Add save backups, multiple slots, and corruption recovery.
5. Add accessibility settings, remappable controls, reduced motion, and onboarding.
6. Add multi-phase bosses and more floor events.
7. Keep the deterministic balance report current across all classes/difficulties.
8. Upgrade the 3D kit materials, lighting, wall fading, procedural icons and
   biome effects without adding asset dependencies.
9. Increase the 3D kit's geometry detail with higher-polygon Blender exports.

Each piece gets focused regression tests plus the full existing sweep. Balance is diagnostic, not a pass/fail assertion.

Status 2026-12-30: all nine pieces are implemented and the sweep above is green.
The presentation work (intent/phase labels, cache/rune models, cursed trade-off
tooltips, both companion slots, and key rebinding) is integrated in
`scripts/main.gd` and `scripts/view3d.gd`.

Graphics pass 2026-12-30: all 77 GLBs were re-exported through Blender with
material improvements and unchanged transforms/bounds. The requested model,
navigation, animation, smoke and boot tests passed; `tests/capture.tscn`
was used for visual review.

Detail pass 2026-12-30: three-segment bevels raised exported geometry from
11,046 to 184,064 triangles across all 77 GLBs. Node transforms remain unchanged;
mesh bounds change slightly because of the bevels. The model, navigation,
animation, smoke and boot tests passed again, and the final 3D capture was
reviewed in `/tmp/opencode/shot_view3d.png`.

Animation/git pass 2026-12-30: saved `assets/models3d/.source/hollowking_kit_animated.blend`
with looping idle motion for 41 models and walk/attack shape-key animations for
the six heroes. `modeltest` (77 files, fails=0) and headless boot passed.
