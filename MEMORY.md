# Depths of the Hollow King — memory

Turn-based roguelike in Godot 4.8 (`/usr/bin/godot`, testable headless). Git repository initialized on `main`.
Entry scene `scenes/main.tscn` → `scripts/main.gd` (view/input/UI), `scripts/game.gd` (run logic),
`scripts/db.gd` (data), `scripts/dungeon.gd` (gen), `scripts/fov.gd`, `scripts/audio.gd` (no-op headless).

## Test trio (run from project root)
```
godot --headless res://tests/sim.tscn     # logic; "fails=0", exit 1 on failure
godot --headless res://tests/smoke.tscn   # UI paths headless; deletes META+save at end
godot --headless --quit-after 12 .        # boot, expect no errors
```

## Systems implemented
- 6 classes: warrior/mage/rogue/cleric/ranger(volley AoE r2.5, cd3)/monk(flurry x2 melee, cd3).
  Class select lays out 3-per-row (DB.CLASSES order), buttons 180x236 at v.position (176,40).
- Combat: statuses `st:{id:{t,p}}` on player+enemies; perks (9, queue blocks actions); enemy specials
  (onhit/drain/enraged bosses); elites (14%); ranged AI; projectiles; traps; 7 shrine kinds.
- Economy: merchant (depth%3==0) buy/sell/train (`train_n`); gold; shops don't consume turns.
- Save: single slot `user://save.json` v:1; deterministic regen `(depth, seed_base+depth*7919)`;
  autosave on depth change/10 turns; S in pause menu; `doors`/`seen_foes`/`kill_counts`/`mbase` keys.
- Vaults: `DB.T.DOOR`; 3x3 chamber carved in a room corner (dungeon.gd `_carve_vault`, BFS `_reachable`
  guard reverts if connectivity breaks); elites drop "key" 75%; bump-without-key costs no turn;
  hoard = gold+pots(+weapon); opened doors saved as `doors` list.
- Difficulty `DB.DIFFS` (story/normal/nightmare): foe_hp/foe_atk/xp_mult/gold_mult; picked on select
  screen (`Diff_<id>` buttons, `_set_diff`), stored in save as `diff`, shown in HUD `[...]`.
- Bestiary: game tracks `seen_foes`/`kill_counts`/`meta_baseline`; main `_merge_bestiary()` folds
  deltas into meta.json `bestiary:{id:{seen,k}}` on `_save_run` (before to_save!) and `_show_end`;
  BESTIARY button on class select opens `_show_bestiary()` panel (ui_layer).
- Meta `user://meta.json`: runs/wins/best_depth/total_kills/bestiary; legacy bonus 10 gold+1 pot per win.

## Gotchas (GDScript 4.8)
- `:=` from Variant/untyped call → "Cannot infer type"; use explicit types.
- `log()` is builtin; use `say()`. JSON numbers may be float — coerce int()/float() on load.
- `_end_turn()` ticks cooldowns the turn they're set → fresh cd 3 reads as 2 in tests.
- Headless never calls `_draw()`; drawing only verifiable visually; smoke covers updates.
- Edit tool: verify function headers after boundary edits; oldString must match exactly.
- Enemy dicts need all keys: id/name/sprite/pos/hp/maxhp/atk/def/xp/tint/scale/ranged/ranged_dmg/
  range/burn/onhit/drain/enraged/elite/boss/final/st/alive.
- Player keys: class/name/sprite/pos/hp/maxhp/mp/maxmp/base_atk/base_def/fov/level/xp/xp_next/gold/
  train_n/inv/weapon/armor/st/perks/power_strike/cd. `game.alive` is top-level.
- Smoke: warriors start gold 0, 2 pot_red; sim random-walk bots die shallow (balance not tested).

- Torchlight: `DB.STATUS["torch"]` (+3 vision, 70 turns); item "torch" (kind tool, sprite torch.png
  from padxl seed 820352079); `fov_now()` = fov + torch power; burnout message in `_end_turn`;
  2+depth/4 on floors, merchant sells (15g), sell 7g; every run starts with 1.
- Wand of Sparks: kind tool, sprite wand.png (same padxl seed); nearest visible enemy ≤7 tiles,
  12 dmg − def/2, burn 2/2, consumed + turn only on a hit (no target = free "fizzles"); floor
  spawn depth≥2, merchant 35g, sell 17g.
- Achievements: `DB.ACHIEVEMENTS` (10 ids); game run counters `torches_lit/vaults_opened/
  elite_kills/boss_kills`; main `_check_achievements()` every `_on_game_changed` (rebuilds
  `_achv_cache` from meta each call — stale cache broke the smoke test), `_toast()` gold label
  fades via `achv_toast_t` in `_process`; meta.json "achv" array; count on MetaLabel; ★/☆ list
  in bestiary panel.
- Cursed gear: "wpn_gloomblade" (t4, atk 11, crit 15) / "arm_dreadmail" (t5, def 8), both
  `cursed:true`; player["cursed"] = ""|"weapon"|"armor"; `_equip` refuses to swap a bound slot
  (no turn cost) and binds on equip; "scroll" (Remove Curse, merchant 60g, sell 0, free if
  nothing bound) and shrine "bless_cleanse" lift it; floor spawn depth≥4, merchant stock
  depth≥6; `_deser_player` defaults the key for old saves; inventory UI marks it red/purple.
- Music: assets/audio/music.wav (32 s seamless loop, Dm–Bb–F–C–Dm–Bb–Gm–A, synth by
  .downloads/make_music.py, 22050 Hz mono); audio.gd `_music` player (LOOP_FORWARD,
  loop_end=data.size()/2) + `toggle_music()`; M in the pause menu only (M is a move key);
  toast feedback; listed in help.
- Late enemies: golem (min 10, def wall), hound (min 11, onhit burn), lich (min 12, ranged 8) —
  pool gating is the `min` field in DB.ENEMIES.
- Rings: third slot `player["ring"]`; ring_power(+2 atk)/ring_sight(+2 fov)/ring_greed(+30% gold
  on pickup)/ring_keen(+15% crit); kind "ring" equips via `_equip` (never cursed); floor spawn
  depth≥3, merchant depth≥4 (price field, resell half); items draw with def "tint" (main.gd
  item loop) so all four share the item_gem sprite; `_deser_player` defaults the key.
- NG+ endless: `game.ng_plus`; win overlay gains "CONTINUE — NEW GAME+" (NgBtn) →
  `game.continue_ng_plus()` (won=false, ng_plus+=1, depth+=1, regen). Enemy/boss hp+atk
  ×(1+0.4·ng), xp ×(1+0.25·ng); `final` boss now `depth % MAX_DEPTH == 0` (15, 30, …);
  `_descend` past MAX_DEPTH allowed once ng_plus>0. Saved ("ng_plus", default 0 for old
  saves). HUD shows "NG+n"; `_meta_run_counted` guard in main.gd so a later death after
  NG+ doesn't double-tally runs/wins (stats-only end screen path).
- Daily challenge: `_daily_seed()` = FNV-ish hash of `Time.get_date_string_from_system()`;
  DAILY CHALLENGE toggle (DailyBtn) on class select overrides the seed edit; `game.daily` flag
  saved (default false for old saves); `_record_daily()` at top of `_show_end` keeps
  meta.json `daily:{date,depth}` best-of-day; DailyLabel shows today's seed + best; HUD tag
  "DAILY". NOTE: `_load_meta()` whitelists keys — add new meta fields there too or they vanish
  on the next save.
- Volume options: audio.gd persists `user://settings.json` {master,music,sfx} (linear 0–1,
  loaded before headless early-return); master → Master bus dB; music/SFX → per-player
  volume_db offsets (`_lin_db` helper; AudioStreamPlayer has NO linear `volume` in Godot 4).
  Pause menu has three HSliders (`Slider_vol_<key>`, step 0.05) + percent labels driving
  `Audio.set_master/set_music_vol/set_sfx_vol`. Do NOT create audio players headless —
  leaks resources at exit.
- Touch controls: `_build_touch_ui()` (3x3 D-pad bottom-left, center=wait; F/I/≡ column
  above the ability button) built once in `_ready`, visible only when
  `DisplayServer.is_touchscreen_available()` and a run is active — `_update_touch_visible()`
  hooked into `_on_game_changed`/`_show_end`/`_show_select`. Handlers `_touch_dir/
  _touch_interact/_touch_inventory/_touch_pause` mirror the keyboard paths (incl. targeting).
  Smoke forces `main.touch_on = true` to exercise them headless.
- Gamepad: `_joy_button` in `_unhandled_input` (InputEventJoypadButton — NOTE: it has no
  `echo` property, unlike keys); D-pad move, A wait, B inventory/cancel-targeting/close-shop,
  X ability, Y interact, Start pause. Left stick edge-triggered via `_poll_stick()` in
  `_process` (deadzone 0.5, dominant axis). Help text lists the mapping.
- Tap/click to move: `game.find_path(to)` — A* 8-way, no corner cutting, enemy tiles
  block except the goal (tapping a foe walks up and bumps). main.gd `_tap_move` (left
  mouse; touch emulates mouse) fills `path_queue`; `_step_path(delta)` in `_process`
  steps one tile per 0.13 s, drops the queue on manual input/overlay/death/world change;
  path drawn as faint dots. Sim tests path validity; smoke steps one tile.
- Hirelings: `DB.HIRELINGS` (war_hound/sellsword/apprentice, min depth 2/4/4, prices 60/110/90);
  merchants stock `merchant["hire"]` options (`_hire_options()`); `game.hire_from_merchant(i)` —
  one companion at a time, second hire refused. `game.hireling` dict {id,name,sprite,tint,pos,hp,
  maxhp,atk,def,xp,level,ranged,ranged_dmg,range}; `_hire_act()` runs after foes in `_end_turn`:
  melee adjacent foe (retaliation 35% foe atk — it can DIE and is gone for good), ranged shoots
  within range, else follows (teleports beside hero if >5 away). `_hire_xp` levels it (+4hp/+1atk,
  need 15·level). `_kill_enemy(e, by_hire)` adjusts the message. `_place_hireling_near()` on every
  floor. Saved ("hireling", legacy default {}); merchant "hire" list saved too (legacy saves
  re-derive it). Drawn with foes + green sliver + level number. Shop UI has a HIRE section.
  NOTE: `_make_enemy` only builds the dict — tests must `enemies.append` themselves.
- Weekly challenge: `_weekly_seed()` = hash of "weekly-<unix_week>"; WEEKLY CHALLENGE toggle
  (WeeklyBtn) mutually exclusive with DailyBtn (`_set_daily`/`_set_weekly` clear each other's
  meta+button); `game.weekly` saved (default false); `_record_weekly()` keeps meta
  `weekly:{week,depth}` best-of-week; WeeklyLabel; HUD tag "WEEKLY".
- Accessibility: `user://ui_settings.json` {shake, cb} via `_load_ui_settings`/
  `_save_ui_settings` (separate from Audio's settings.json — Audio rewrites its file);
  pause menu CheckButtons `ShakeChk`/`CbChk`; `_draw` gates camera shake on `shake_on`
  and swaps foe/hireling HP bars to blue/orange when `cb_palette`.
- Relics: `DB.RELICS` (5 passives: vampiric_fang/coin_of_greed/stone_heart/ember_idol/
  hollow_crown) + `DB.RELIC_IDS`. Non-final bosses drop one via `game._drop_relic(pos)`
  (auto-adds, no ground item; gold fallback when all 5 held). `game.relics` Array +
  `game.relic_stone` counter, saved (legacy default empty). Effects hooked in:
  `_melee_attack` (fang heal dmg/3, idol burn 2t), `_pickup_at` (greed +25% AFTER ring
  bonus), `_kill_enemy` (stone +2 maxhp/kill cap 20), `_enemy_act` melee (crown 15% miss
  + early return). Inventory panel lists them under a RELICS header.
- Floor modifiers: `DB.FLOOR_MODS` (blood_moon/dark_fall/midas_touched/swarm) +
  `FLOOR_MOD_IDS`. `_gen_depth` rolls one per floor (25% plain) into `game.floor_mod`;
  announcement logged; HUD tag `[MOD NAME]`. Hooks: `_make_enemy` (blood_moon hp/atk
  ×1.3, swarm ×0.7), `_spawn_things` (swarm n×1.5), `fov_now` (dark_fall −2, floor 2),
  `_gold_mult()` (blood_moon 1.5 / midas 2.0) applied in `_pickup_at` + chest gold.
  Saved (legacy default "", bogus ids rejected). SIM NOTE: tests comparing stats/gold/fov
  must pin `game.floor_mod = ""` first — the roll is random per `new_run`/`_gen_depth`.
- True Ending + blink fizzle: winning with ALL 10 `DB.LORE` fragments in meta
  (`lore` key) appends the epilogue to the win screen and unlocks achievement
  20 `truth_seeker` (unlocked directly in `_show_end`, not `_check_achievements`).
  Smoke tests both paths (complete → epilogue + unlock; one fragment missing →
  no epilogue) by rewriting meta `lore` and resetting `_meta_run_counted`.
  Blink fizzle test in sim: fill every floor cell with a fake foe (`{"pos","alive"}`
  dicts suffice — `scroll_blink` only reads those two keys), assert no move, no
  scroll spent, no turn; then clear foes, same scroll blinks and spends a turn.
  NOTE: `player["inv"]` is a plain Array of id strings (append/has/erase), not a dict.
- Achievements now 20 (truth_seeker added with the True Ending): lore_scholar, truth_seeker,
  relic_hunter (≥1 relic), fully_reliqued (all 5),
  storm_blessed ("Crimson Escape": alive at ≤30% HP on a blood_moon floor),
  company (hireling held at depth ≥2), charmed (fairy_blessings ≥1),
  caravan (caravan_trades ≥1). All checked live in `_check_achievements`.
  Counters live on game: `fairy_blessings` (bumped in `_fairy_blessing`),
  `caravan_trades` (bumped in `shop_buy` when `merchant["wander"]` is true; the
  wandering merchant dict carries `"wander": true`, saved). Reset in `new_run`.
- Floor events: `DB.EVENT_KINDS` (fairy/merchant). `_end_turn` → `_tick_events()`:
  5%/turn spawn (depth ≥2, one at a time) into `game.events` [{kind,pos,t}]; merchant
  only when the floor shop is empty, leaves after t=25 turns. `game.event_near()`
  (≤1.5 tiles); `game._event_interact()` — fairy: `_fairy_blessing()` (heal 60% /
  gold 15+3·depth / atkup 4t+3 / cleanse poison·burn·weak) then vanishes; merchant:
  adopted into `merchant` (stock+hire) and vanishes. main.gd `_try_interact()` routes
  F/Y/touch through events first (adopted merchant opens the shop at once); hint +
  pulsing fairy glow / green-tinted cart drawn; help text updated. Saved ("events",
  pos as [x,y], legacy default [], unknown kinds rejected).
- Bounties: merchants (floor + wandering) carry `"bounties"` — `_make_bounties()`
  offers 1–2 hunts (enemy from `DB.enemy_pool(depth)`, need = 4+depth+rand4,
  reward = need·(8+depth)). `game.take_bounty(idx)` records one in
  `bounties_taken` [{id,need,done,reward}] (no turn; one hunt per foe kind).
  `_kill_enemy` fills `done` and pays `reward` + bumps `bounties_done` on
  completion. Shop panel: BOUNTIES section (take buttons + progress labels).
  Achievement 17: bounty_master. Saved ("bounties_taken"/"bounties_done"/
  "fairy_blessings"/"caravan_trades" + merchant "bounties"; unknown foe ids
  dropped on load, legacy default empty).
- Mimics: `DB.ENEMIES["mimic"]` (sprite item_chest, `"pool":false` — `enemy_pool`
  skips non-pool foes) springs from ~17% of chests opened at depth ≥2:
  `_open_chest` spawns it beside the chest (never on the hero's tile) with a
  curse sting and no loot. Boss floors roll no floor modifier (plain).
  Achievement 18: chest_buster (kill_counts["mimic"] ≥ 1).
  SIM NOTE: sim.gd is ONE scope — fresh test vars must not reuse earlier names
  (mg, me, spawned all collided; block now uses mim/mime/spawned2).
- Scrolls: two new tools in `_make_shop_stock` (map 50g, blink 45g):
  `scroll_map` reveals every non-wall tile (explored[i]=true); `scroll_blink`
  teleports to a random floor cell ≥8 from every living foe — fizzles (no turn,
  scroll kept) when the floor is too crowded. Both consume a turn on success.
  Sprites reuse item_gem / pot_blue (no new asset files).
- End screen: `main._run_summary()` appends the run's deeds (relics, elites,
  bounties, fairy blessings, caravan trades, mimics) to the stats line on both
  end paths. Elites drop a scroll 25% of the time (scroll/scroll_map/scroll_blink).
  SIM NOTE: `capitalize()` in the summary broke a case-sensitive smoke check —
  compare via `to_lower()`.
- Death causes: `game.death_by` names what landed the killing blow (melee foe
  name, "a hidden trap", "a cursed shrine", projectile src, DOT status name via
  the maxmp marker in `tick_statuses`); end screen appends "Slain by …".
  Projectiles carry "src" (saved/loaded). Reset in `new_run`.
  SIM NOTE: death is only detected by `_check_player_death()` (called from
  `_end_turn`); tests calling `_enemy_act`/`tick_statuses` directly must call
  it themselves — and the guard is `if X.alive: fail` (inverted checks once
  made broken tests "pass").
- Fairy merchant: 30% of wandering-merchant events roll `"fairy": true` (event
  dict + merchant dict, both saved/loaded; the fairy merchant's empty `hire`
  list is NOT refilled by the legacy-load fallback). Stock = `_make_fairy_stock()`:
  potions at 75%, torch 11, all 3 scrolls, and `fairy_bless` (40+depth*3, a
  DB.ITEMS tool entry that `shop_buy` turns into `_fairy_blessing()` instead of
  `_give` — never enters the pack). Drawn pink; distinct hint text. Purchases
  count as caravan_trades.
  SIM NOTE: smoke's "empty run summary" check must reset every counter
  `_run_summary` reads (caravan_trades was missed once).
- Lore codex: `DB.LORE` (10 fragments of the Hollow King's story). 1–2
  `lore_tablets` per non-boss floor (`_spawn_things`); F beside one reads it
  (`game.read_tablet()` → `lore_found`, deduped, tablet erased). Drawn as a
  grey slab with a pulsing rune; hint + `_try_interact` branch (after events,
  before merchant). Saved/loaded (`lore_found`, `lore_tablets`). `_merge_bestiary`
  folds `lore_found` into meta `lore` (whitelisted in `_load_meta`). The
  bestiary panel gained a "LORE OF THE HOLLOW KING" section (??? when unread).
  Achievement 19: lore_scholar (5 fragments in one run).
- Fairy wares: `_make_fairy_stock` now carries exactly ONE random ring
  (ring_sight/greed/keen) at 1.5× its shop price (int(float(p)*1.5) — match
  this formula in tests), then fairy_bless. Old "no gear" fairy test replaced:
  exactly one ring, no weapons/armors, ring buyable+equippable.
- Bestiary slayer ranks: `main._kill_rank(k)` (★10/★★25/★★★50, colored) appended
  to "slain ×N" rows; lore tablets: floors at depth ≥5 always carry 2 (else 35%
  chance), tested via `depth = 6; _gen_depth()`. Smoke gotcha re-confirmed:
  `var x := main._load_meta()` fails type inference in smoke (untyped `main`) —
  write `var x:Dictionary = main._load_meta()`.
- Lava pools: `DB.T.LAVA = 3`; `DungeonGen.generate` carves 1–3 2×2 pools inside
  rooms (never start/stairs; rooms ≥2) at depth ≥6, atlas = floor pool.
  `walkable()` accepts FLOOR **or** LAVA (lava bites); `_floor_cells` still
  FLOOR-only so items/foes/traps/shrines/tablets never sit on lava.
  `player_move` calls `_lava_at(target)` after `_trap_at`: 2+depth/2 damage,
  death_by "the lava flows", SFX playerhit. Drawn with a pulsing double glow
  (tile loop) + orange on the minimap. Deterministic per seed → save-safe.
- Ember Ward: `ring_ember` (110g, "Ring of the Ember Ward") negates all lava
  damage (`_lava_at` early-return with a ward line). Shops stock it only at
  depth ≥6 (appended to the ring pool there). Sim test: equip → `_lava_at`
  leaves hp untouched.
- Second abilities (key R / right-shoulder / second bottom button):
  `DB.CLASSES[*]["ability2"]` + `game.use_ability2()` (mirror of `use_ability`,
  same cd-tick convention, `player["cd"]` saves generically). Warrior bulwark
  (defup 3/3), Mage spark (AoE ≤5, 6 MP, 8+lvl−def/2), Rogue smoke (weak 2 on
  foes ≤2.5), Cleric purge (erases poison/burn/weak/freeze/stun; empty = free),
  Ranger triple (3× `_melee_attack`, range 7), Monk palm (stun 2, range 2).
  UI: `ability2_btn` beside `ability_btn` (same three visible-toggle sites),
  `_update_ability` names it, KEY_R, `JOY_BUTTON_RIGHT_SHOULDER`.
  Sim has its own `_abilities()` function scope (no giant-scope name clashes —
  prefer new funcs over appending to `_mechanics`).
- Tempo perk + shrine inscriptions: `DB.PERKS["tempo"]` −1 ability cd per
  stack (min 1) via `game._set_cd(ab, base)` (all 10 cd sites route through
  it); every `DB.SHRINES` entry gained an `"epi"` inscription spoken first by
  `_trigger_shrine`. Sim `_tempo()` in its own scope. Note: power_strike base
  cd is 4, not 5 — check the branch before writing cd expectations.
- Shop restock: `game.restock_cost()` (25+depth*5) + `game.shop_restock()`
  rerolls a wandering merchant's stock (fairy refuses); no turn spent; stock
  already save-serialised. "RESTOCK" button row in `_update_shop`, `_on_restock`.
  Test note: GDScript `==` on Arrays is deep equality — don't assert reroll
  changed the stock by `==`; empty it first and require a refill.
- Enemy resistances: `"res"` (flat % cut on direct damage) on skeleton 10,
  ghost/zombie/wraith 15 (ghost_lord 15), golem/lich 20. `game._res_dmg(e, dmg)`
  (min 1) applied at the six player→foe direct-damage sites (melee, hire melee/
  shoot, wand, spark, fireball); status ticks and thorns bypass it. Persisted
  via the enemy dict; `_deser_enemy` defaults missing `res` to 0 for old saves.
  Bestiary row appends "· resists N%". Sim `_resist()` (re-add the foe to
  `enemies` before `to_save` — the list was cleared mid-test).
- Dread Ground floor modifier: `dread_ground` (5th FLOOR_MOD) — each kill has
  a 20% chance to bind (`player["cursed"]`) the hero's weapon or armor if
  nothing is cursed yet; ring never cursed; once bound it holds. Hooked at the
  end of `_kill_enemy`. Sim `_dread()`: 200 kills must curse exactly once,
  plain floor never.
- Swipe-to-move (touch/mouse): left-button press records `_swipe_from`; on
  release, displacement >40px is a drag → `_swipe_dir` (dominant axis;
  diagonal when both >24px) → one `_touch_dir` step; shorter stays a tap-path.
  `var disp := event.position …` fails to infer (event untyped) — annotate
  `var disp:Vector2`. Smoke checks `_swipe_dir` mappings.
- Runeshard: `wpn_runeshard` (tier 4, atk 8, crit 5, `res_shred:25`, purple
  wpn_blade sprite) in `WEAPON_TIERS[4]`. `_res_dmg(e, dmg, by_player)` shreds
  res for the hero's own strikes only (melee/wand/spark/fireball pass true;
  hireling strikes do not). Sim extended inside `_resist()`.
- Fleeing vermin: `DB.FLIERS = ["rat","bat"]`; `game._flee_step(e)` — below
  30% HP (and not elite/boss/final) the foe steps to the walkable neighbour
  furthest from the hero (never onto the hero or another foe); `_enemy_act`
  checks it first and returns (cornered = it fights on). Sim `_flee()`
  (`var far:Vector2i = …` — `player["pos"]` is a Variant, `:=` fails).
- Hunter's Pack: `pack` floor modifier (6th) — `_pack_bonus(e)` gives +1 atk
  to a foe with a living foe within 1.5, added in `_enemy_act`'s melee dmg.
  Dead neighbours don't count; plain floors never. Sim `_pack()`.
- Elite guards: `game._promote_elite(en)` (idempotent — early-returns on an
  already-elite dict) extracted from `_make_enemy`'s inline elite branch.
  Boss floors (`depth % 5 == 0`) now spawn two elite guards beside the boss.
  Sim `_boss_guards()` — note `_gen_depth()` generates for the CURRENT depth,
  so set `g.depth = 5` before calling it.
- Boss hoard: every NON-final boss death drops gold (25+depth*3), pot_red and
  one random scroll ("hoard spills"). Final boss unchanged (relic + gold).
  Sim `_boss_loot()` (gen depth 5, kill boss, check items grew by ≥2 and
  contain gold/pot_red/a scroll id).
- Treasure goblin: `goblin` enemy (pool:false, mon_rat sprite tinted gold,
  hp 7, atk 2, xp 12, min 2) spawns 30% of floors at depth ≥2, never on boss
  floors. `DB.FLEE_ALWAYS = ["goblin"]` — `_flee_step` lets them run at any HP
  (rat/bat still need <30%). Death drops gold 20+depth*2 (+40% a potion/scroll).
  Sim `_goblin()` (fixed seed 999 keeps the depth-1 check deterministic).
- Goblin purse-snatch: on its FIRST flee step, a goblin steals
  min(gold, 5+depth) from the hero (needs ≥10 gold); flag `e["stole"]` on the
  enemy dict (extra keys survive `_deser_enemy`'s duplicate). Sim `_goblin()`
  extended.
- Void Herald: `herald` enemy (pool:false, mon_ghost tinted violet, res 10,
  min 4) spawns 20% of floors at depth ≥4, never on boss floors. Never strikes:
  its turn chants atkup+defup (2 turns, power 2) to living foes within 2.5,
  never itself. Foe statuses now MEAN something: melee dmg adds
  `status_power(e,"atkup") - status_power(e,"weak")` (rogue's smoke weak finally
  bites), and `_eff_def(e)` (def + Shielded power) replaces raw `e["def"]` at
  all six player→foe damage sites. `status_power` tolerates a missing "st".
  Sim `_herald()`.
- Blink bug found by RNG shift: the shuffle could put the hero's OWN cell
  first, fizzling the scroll on an empty map — the loop now skips
  `c == player["pos"]`.
- D-pad auto-repeat: D-pad buttons now use `button_down` → `_repeat_start`
  (first step immediately, then repeat after 0.35 s delay, 0.16 s cadence via
  `_repeat_tick` in `_process`); `button_up` → `_repeat_stop`. The wait centre
  never repeats. Any `_touch_dir` call (swipe, stick, keys) cancels the repeat;
  tick also self-cancels on overlays/targeting/perk queue. Smoke checks timer
  decay + stop.
- Amplify perk (11th PERK, passive): `amp` stacks scale the second ability's
  own numbers in `use_ability2` — bulwark defup power 3+amp, spark dmg +2/stack,
  smoke weak power 2+amp, palm stun 2+amp (triple/purge unchanged). Sim
  `_amplify()` — remember statuses tick the turn applied, so palm's stun reads
  one lower than set (amplified 2, plain 1).
- Herald escorts: on depth ≥9 floors a spawned herald brings 2 wraiths (spawned
  via `_make_enemy("wraith", …)`, bypassing the min-depth pool rule). Sim
  `_herald()` scans 30 fixed seeds at depth 12: any herald floor must have ≥2
  wraiths.
- Locked chests: from depth 3, 35% of chests spawn `locked:true`; walking into
  one without a key says so and leaves it shut; with a key it's spent and the
  chest opens normally (mimic roll still applies). `locked` persisted in
  to_save/load items (the deserializer whitelists keys!). Draw: small gold
  clasp dot when visible. Sim `_locked_chest()` (depth 1 never locks; 12
  depth-5 seeds must lock at least one).
- Trapmaster perk (12th): hidden traps draw for heroes with a stack (main
  `_draw` gate reads `player["perks"]["trapmaster"]`; logic untouched — stepping
  still springs them). Sim `_trapmaster()`.
- Midas greed: on `midas_touched` floors each gold pickup has a 15% chance to
  raise a Golden Stone Golem (golem, gold tint, "Golden" name prefix) on a
  neighbour of the hero. Plain floors never. Sim `_midas_greed()`.
- Gold Coffin achievement (21st): unlocks when the run ends with the hero dead
  carrying ≥200 gold — checked in `_check_achievements` (gated `not game.alive`,
  which runs from `_on_game_changed` before `_show_end` sets `ended`). Smoke
  sets alive=false + 250 gold and checks meta. (Watch: smoke.gd has a pre-existing
  `ach_arr` in the same scope — new vars there need fresh names.)
- Herald satchel: a slain herald drops `scroll_map` + gold 12+depth
  ("satchel spills"). Sim `_herald()` extended.
- Void Ring: `ring_void` (price 95, violet gem) — `_status_bonus()` returns its
  `status` value (1) and is added at the five hero→foe status-power sites
  (ember_idol burn, wand burn, smoke weak, venom poison, fireball burn);
  stocked by floor drops, shops and the fairy. Sim `_voidring()` (poison is the
  ROGUE ability, not the mage's).
- Bog Spitter: `spitter` enemy (pool, min 6, mon_slime tinted bog green,
  onhit poison 3/2) — joins the regular depth-6+ pool, no code beyond db.gd.
  Sim `_spitter()` (adjacent blow leaves the hero poisoned).
- Hireling Finisher: `_hire_finisher(e)` — a level-3+ hireling deals ×1.5 to
  foes at ≤30% HP; multiplied into both `_hire_melee` and `_hire_shoot` before
  the `maxi(1, …)` clamp; announced on reaching level 3. Sim `_hirefin()`.
- Boss enrage: ALREADY existed before this batch — `_check_enrage(e)` in
  game.gd (~1228): boss, not yet enraged, ≤30% HP → `enraged=true`, atk ×1.4
  once; called from `_melee_attack` and the thorns site; `enraged` whitelisted
  in `_deser_enemy`; tested in sim `_mechanics` (Slime King, atk 10→14).
  This batch added one more call site: `_enemy_act` top, so a boss hurt by
  ranged/status damage also enrages on its next turn (idempotent). Sim
  `_enrage()` (via `_enemy_act`, ×1.4).
- Purse insurance: merchants (never the fairy) sell a one-shot writ —
  `game.insured`, `insurance_cost()` = 20+depth*3, `buy_insurance()`; a goblin
  theft while insured is refunded in full at once (in `_enemy_act`'s flee
  branch) and the writ is spent. Persisted in save (`insured`), reset in
  `new_run`. Shop row + `_on_insure`. Sim `_insurance()`.
- Chain bounties: `_make_bounties` tags each offer with `"chain"` (= run
  `bounties_done`, already persisted) and pays `need*(8+depth)*(1+0.25*chain)`;
  completion says word spreads. Shop offer row appends "(chain +N%)". Old
  saves' offers lack the key — `.get("chain", 0)`. Sim `_chainbounty()`.
- Ice (`DB.T.ICE = 4`): walkable; carved in 2×2 room patches from depth 8
  (dungeon.gd, never start/stairs; floor atlas). `player_move` slides the hero
  one step onward when the tile stepped ON is ice (same direction, blocked by
  walls/enemies; slide tile springs traps and lava). Draw: pale sheen +
  highlight line; minimap pale blue; help text mentions ice. Sim `_ice()`
  (slide, blocked slide with a forced wall, no ice at depth 7, some at 8).
- New achievements (24 total): `eternal_delve` (win an NG+ run), `insured`
  (writ paid a theft back; run counter `insured_paid`, persisted), `chain_master`
  (3 bounties in one run). Checked in `_check_achievements`; smoke covers all
  three. Sim `_insurance()` asserts `insured_paid`.
- Echo Shard (`shard_echo`, tool, 70g, cyan gem): `use_item` resets every
  entry of `player["cd"]` to 0, consumes, spends a turn; silent (no spend) when
  all cds are already 0. Stocked by shops (70) and the fairy (52); joins the
  elite 25% drop pool. Sim `_echo()`. Side fix: `_end_turn` now clamps cd ticks
  at 0 (`maxi(0, …)`) — they used to drift negative forever.
- Arms dealer: merchant events roll `dealer:true` (25% of non-fairy
  merchants); `_make_dealer_stock()` sells this floor's tier weapon/armor at
  1.5× `_gear_price` plus a 1.5× ring from depth 4 — never trinkets, hires,
  bounties, training or insurance (UI rows gated on `merchant.dealer`; the
  training block indented under its guard). `shop_restock` rerolls dealer
  stock. `dealer` persisted on events AND the merchant (legacy hire fallback
  skips dealers). Sim `_dealer()`.
- Fuzz test (`_fuzz` in sim.gd, registered after `_dealer`): auto-plays 18
  runs (6 classes × 3 seeds) of 420 turns each — greedy toward the nearest
  foe, random walk otherwise, perks auto-taken, HP/MP topped up so runs go
  deep; asserts the hero never ends a turn inside a wall. ~7.2k turns per
  suite, no failures. GDScript gotcha: `var _ := x` is a parse error, and
  typed loops need `Array[Vector2i]` not `Array` of Arrays.
- Slime King: `DB.ENEMIES.slime_king` (mon_slime, gold tint, onhit weak).
  `_spawn_event` rolls "king" at depth ≥5 (35% when it would be a plain
  fairy) and spawns `_promote_king`'d foe immediately (hp×2.6, atk×1.4,
  def+2, xp×3, scale 1.45; idempotent). `_kill_enemy` pays 30+depth*3 gold,
  drops a guaranteed `shard_echo` at its feet, plays "gold" SFX (there is no
  "loot" SFX). `king` survives save/load via `_deser_enemy`'s duplicate(true).
  Sim `_slimeking()` (promote, idempotence, loot, spawn at 6 not at 4).
- Wishing Well shrine (`shrine_gamble`, in DB.SHRINES): `_gamble_well()` —
  pay 25 gold, 50% chance of 60 back; poor hero is told and not charged.
  `_trigger_shrine` routes to it. Sim `_gamble()` (400 flips: both outcomes,
  exact gold math, no charge when poor, shrine consumed via `_shrine_at`).
  Note: heredoc appends to sim.gd must use REAL tabs — a literal `\t` block
  is a GDScript parse error.
- Biome props: each `DB.BIOMES` entry carries a `"prop"` (pebbles/bones/
  crystals/moss/embers). `_draw`'s tile loop flecks ~7% of visible FLOOR
  tiles with a deterministic hash of (x, y, seed_base): pebble dots, a bone
  line, a crystal triangle, moss circles, or pulsing ember dots. Smoke checks
  every biome has a prop.
- Cursed dealer: 40% of arms-dealer rolls carry `cursed:true`. Opens a shop
  (`dealer` + `cursed` flags) selling Gloomblade and Dread Mail at 0.6×
  `_gear_price` (the only discount in the game), Scroll of Remove Curse at 75
  (marked UP over the 60g shop price — the cure is the trap) and an Echo Shard
  at 60. `_make_cursed_stock()`; `shop_restock` rerolls it; `cursed` persisted
  on events and the merchant; shop header reads "CURSED WARES" in purple.
  Training/insurance/bounties already gated off by the `dealer` flag.
  Sim `_cursed_dealer()`. Gotcha: DB.ITEMS gear/scrolls carry no "price" key —
  compare against `_gear_price()` or hardcoded shop prices.
- Exterminator achievement (25 total): `kill_counts.size() >= 12` (distinct
  foe kinds slain this run) in `_check_achievements`; smoke seeds a 12-kind
  dict and checks the unlock.
- Guild rep: meta `bounties_total` (whitelisted in `_load_meta`!), folded in
  `_merge_bestiary` from `bounties_done - meta_bounty_base` (baseline
  persisted, no double-count on autosaves/re-merge). `guild_discount()` = 1%
  per 5 total bounties, cap 20%; set on `game.guild_disc` at run start and
  save-load; `shop_buy` pays `price*(100-disc)/100` (min 1); shop header shows
  "guild discount -N%". Sim `_guildrep()` (discounted + full price), smoke
  checks the fold, the discount formula and the no-double-count.
- Minimap pins: `game.pinned_foes()` returns living bosses' positions; the
  MiniMap draws them through fog as pulsing red squares (a quest compass —
  sight rules unchanged for other foes) and a wandering merchant's stall as a
  violet square. Sim `_pins()` (plain floor empty, depth-5 boss pinned, dead
  boss unpinned).
- Hireling quips: `DB.HIRELINGS[*]["quips"]` (3 lines each); `_hire_quip(force)`
  says one, throttled to 15 turns unless forced (hire, level-up, boss kill).
  `hire_quip_turn` not persisted (throttle only). Sim `_quip()` (roster check,
  join quip, throttle, refire after 15 turns). GDScript gotchas hit again:
  `chr()` doesn't exist (use `char()`), and `\\"` sequences written through a
  Python heredoc into GDScript string literals corrupt easily — verify with
  `godot --headless --check-only --script scripts/X.gd` after touching db.gd.
- Candidate next mechanics: a second hireling slot at high level; cursed
  gear that grants a drawback-plus (trade-off build); more floor events.- Resolution/rendering batch (2026-12-27): viewport 1152x720 -> 1536x960
  (project.godot), `default_texture_filter=0` (nearest), all UI coordinates
  via `VW`/`VH` constants in main.gd, `_camera_offset()` and scaled-sprite
  rects `.round()`ed. Sim x3 fails=0, smoke fails=0, boot clean.
- AA-polish batch A — game feel (2026-12-27):
  - Lunge: `signal lunge(from,to)` in game.gd emitted by `_melee_attack` and
    foe melee; main.gd `_on_lunge` pushes a 11px decaying offset per attacker
    (player key "p", foes keyed by vid). Purely cosmetic.
  - Foe visual ids: `vid_ctr` on game, `"vid"` on every foe dict (fresh ones
    assigned in `load_save`); main.gd `foe_vis` slides each foe toward its
    logical tile (14 tiles/s, snap past 2.5 tiles), player `ply_vis`,
    hireling `hlr_vis` likewise; reset via `vis_ready=false` at run start.
  - Camera glide: `_camera_offset()` no longer rounds; `cam_cur` moves toward
    it at 1500 px/s (snap on new floor / >6 tiles); `_draw` uses rounded
    `cam_cur`; `_tap_move` maps clicks through `cam_cur`.
  - Particles: `_on_fx` spawns a burst (6, or 12 for "slain", 5 rising for
    "+N", 8 for slide/echo) riding the popup color; stepped in
    `_animate_visuals` (drag 2.2, gravity +26, life fade), drawn last in
    `_draw`, capped 240.
  - Idle bob: foes sine-bob +-1.3px, phase keyed by vid.
  - F11 fullscreen toggle in `_unhandled_key` (must use
    `DisplayServer.WINDOW_MODE_FULLSCREEN` — `DisplayServer.WindowMode.FULL-
    SCREEN` does not exist in 4.8 and is a parse error).
- AA-polish batch B — visual/UI (2026-12-27):
  - Shared UI theme `_make_ui_theme()` (dark slate buttons, violet trim,
    rounded panels) set on the Window — CanvasLayer has NO `theme` property.
  - Radial vignette (`GradientTexture2D`, 384x240, FILL_RADIAL) drawn over
    the world under popups/text.
  - HP ghost bars: `ghosts` dict (vid/"h") trails real HP fractions at 0.30/s,
    drawn pale-yellow under foe/hireling bars.
  - Panel fades: `_fade_in()` on inventory/shop open; title breathes on the
    select screen (`select_title.modulate.a` sine in `_process`).
  - Layout fixes found by screenshotting: PRESET_CENTER_TOP + `.position`
    baked against a zero-width parent threw every centered VBox off-screen —
    use PRESET_TOP_LEFT + explicit `custom_minimum_size` widths (select 800,
    bestiary 600, end 400); class cards rebuilt as PanelContainer cards
    (icon/name/stats/autowrapped blurb, hover brighten, gui_input click —
    Button icons overlapped text); inv panel 336px, shop 420px wide (rows
    clipped prices at the old 268/288).
  - Dev-only screenshot harness: `tests/capture.tscn/gd` boots the real game
    on DISPLAY=:0 (user session has one), scripts moments via main's private
    members, saves PNGs to /tmp/opencode. `get_viewport().get_texture()
    .get_image()` needs explicit `var x: Image` — `:=` from untyped call is a
    parse error. Not part of the test trio.
- Trio green after both batches (sim x3 fails=0, smoke fails=0, boot clean).
- Next polish candidates: enemy hurt-flash tint pulse, staircase/descent
  transition wipe, ambient audio layering, window icon, menu backdrop art.
- AA-polish batch C (2026-12-27):
  - Enemy hurt-flash: `hflash` (vid -> 1.0, decays 4/s in `_animate_visuals`);
    `_on_fx` marks the foe at a "-N" popup position; the foe's draw tints
    toward white by strength*0.85.
  - Floor-change wipe: black `wipe` ColorRect over the flash; `_on_game_changed`
    dips alpha 0.85 -> 0 over 0.5 s when `game.depth != last_depth`. NOTE:
    `changed` is emitted only at the end of `_end_turn` (game.gd:1899), and
    descent routes through it — tests/captures that call `game._descend()`
    directly must follow with `_end_turn()` or the HUD/wipe never fire.
  - Window icon: padxl-rendered 512px keyhole-in-bricks (seed 731169593,
    /home/andrey/AI/outputs/pixel-art-diffusion-xl/padxl-20261227-181106-5f7530.png),
    edge-flood-fill background removed, bbox-cropped, centered on dark slate,
    128px -> res://icon.png; project.godot `config/icon` updated, default
    icon.svg deleted. User directive: do not generate more assets; free ones
    from the internet are allowed.
  - Capture harness extended: hurt flash + descent shots. Verified visually:
    wipe dips on descent, HUD updates to the new depth/biome.
- Trio green after batch C (sim x3 fails=0, smoke fails=0, boot clean).
- AA-polish batch D (2026-12-27):
  - Fireball targeting preview: while `game.targeting`, `_draw` marks each
    cardinal ray with a pulsing ember line + dots (stop at walls; the first
    foe's tile gets an orange tile flash). Alpha bumped to 0.40/0.75 after
    the first pass proved too faint on bright floors. NOTE: entering
    targeting redraws via the turn's `changed.emit()` — a direct
    `game.targeting = true` in tests needs `main.queue_redraw()`.
  - Perk overlay: buttons became PanelContainer cards (gold name, autowrapped
    blurb, hover brighten, gui_input click) + `_fade_in`. GOTCHA: anchors
    set before a Control is parented to a Node2D root never resolve —
    `_perk_ui` came out 0x0 and the dim ColorRect covered nothing; fix is
    explicit `size = Vector2(VW, VH)` on both (select_panel/bestiary worked
    only because their parent path differs — always size explicitly).
  - Boss-floor banner: big centered label at 30% height; `_banner_floor()`
    runs from the depth-change branch of `_on_game_changed`, reads the first
    living `boss` enemy's name, red "-- NAME --" for 2.6 s
    (`_banner_show` tween: 0.35 in / hold / 0.6 out).
- Trio green after batch D (sim x3 fails=0, smoke fails=0, boot clean).
- Next candidates: end-screen polish, hit-stop (brief freeze on crits),
  low-HP heartbeat audio, menu dust particles, touch-control styling.
- AA-polish batch E (2026-12-27):
  - Crit hit-stop: a crit's yellow "-N" popup sets `hitstop = 0.07` via a
    `set_ignore_time_scale(true)` tween; `_process` returns early while it
    runs (freezes visuals, not logic).
  - Low-HP vignette: red radial `vignette_red` as a `TextureRect` in the UI
    layer (`vred`), driven in `_process` — under 30% HP it pulses faster and
    stronger the lower the health. GOTCHA: CanvasItem has no
    `draw_texture_rect_modulate`; modulated overlays must be Control nodes.
  - End screen: title 30px, coloured verdict (gold win / red death), column
    widened to 560, `_fade_in(overlay)`.
- Trio green after batch E (sim x3 fails=0, smoke fails=0, boot clean).
- Remaining polish candidates: touch-control styling, menu dust, window
  position/size memory, per-biome ambient tint, pause-menu buttons.
- AA-polish batch F (2026-12-27):
  - Pause menu: RESUME / SAVE & QUIT / HELP buttons under the key list
    (same actions as ESC/S/H; lambdas mirror the key handler).
  - The 0x0 anchor bug also hit `_pause_ui` and `_help_ui` (Control added to
    the Node2D root) — their dims never covered the world. Both now use
    explicit `size = Vector2(VW, VH)`; verified the dim finally darkens the
    world behind the pause. RULE: every full-screen Control parented to the
    root gets explicit sizes; anchors before parenting are unreliable here.
  - Title-screen dust: CPUParticles2D (46 motes, 7 s life, rect extents
    VW/2 x VH/2, slow upward drift, violet 0.35 alpha) added to
    select_panel between bg and content — hides with the panel.
    GOTCHA: `Image.fill` exists, `ImageTexture.fill` does not.
- Trio green after batch F (sim x3 fails=0, smoke fails=0, boot clean).
- Polish state: feel (interp/lunge/particles/hit-stop/cam), look (theme/
  vignettes/ghosts/banners/cards/fades/dust/icon), UX (targeting preview,
  pause buttons, F11) all done and verified by screenshot. Remaining ideas
  are marginal: window-position memory, biome ambient tint, more SFX variety.
- AA-polish batch G (2026-12-27):
  - Corpse dissolve: when a visible foe dies, `_animate_visuals` snapshots it
    into `dying` (pos/tint/scale/sprite), fades alpha at 2.2/s and draws it
    under the living foes — no more instant pop-out.
  - Stairs beacon: explored stairs get a pulsing gold outline (2 px, 0.18–0.4
    alpha, ~1 s cycle). `_process` now `queue_redraw()`s every frame while a
    run is active so the beacon, bob and embers breathe between turns.
  - Biome tint: a 6%-alpha full-screen wash of `game.biome["tint"]` over the
    world, under the vignette — Rust reads warm, Frost cold, Pits ember-red.
  - First-run hint toast ("Arrows/WASD move · bump to attack · F interact ·
    H help") at run start, once ever — `hint_seen` added to the `_load_meta`
    whitelist (bool branch; the whitelist loop casts ints).
  - Corrupt save: `_load_run` with an unparseable save now deletes it and
    toasts instead of silently doing nothing.
- Trio green after batch G (sim x3 fails=0, smoke fails=0, boot clean).
- AA-polish batch H (2026-12-27):
  - Impact shake: any red "-N" fx (the hero taking a hit) rocks the view
    (`shake = maxf(shake, 0.45)`, honours the shake accessibility toggle).
  - Manual saves (S key, pause SAVE & QUIT button) toast "Run saved.";
    autosaves stay silent.
  - Window geometry memory: `_restore_window()` in `_ready` re-applies
    win_pos/win_size from ui_settings.json (sanity-checked against the
    screen); `close_requested` writes them back via `_remember_window`.
    `_save_ui_settings` now merges into the existing file (it used to
    overwrite and would have eaten the window keys); `_load_ui_settings_raw`
    is the shared reader.
- Trio green after batch H (sim x3 fails=0, smoke fails=0, boot clean).
- AA-polish batch I (2026-12-27):
  - Item tooltips: `_item_blurb(id)` renders one line per item kind (weapon
    atk/crit/mp/res-shred, armor def, each ring's effect, potions, torch,
    wand, scrolls, echo shard, curse warning). A shared `tip` PanelContainer
    shows it on hover for inventory AND shop rows; `_hide_tip` on panel
    rebuilds. Tooltip label needs `custom_minimum_size.x = 276` or autowrap
    makes the panel a 300x320 tower.
  - THEME GOTCHA (the big one): **Window.theme / root Window.theme is NOT
    consulted for Control theme lookups in Godot 4.8** — `wnd.theme = t`
    assigns fine but every PanelContainer/Button still resolves the engine
    default (verified: `get_theme_stylebox` returns (0.1,0.1,0.1,0.6) either
    way). Fix: `_apply_theme(node)` walks the layer and the root after
    `_build_ui`, pinning `ui_theme` onto every top-level Control (children
    inherit); the dynamic overlays (_perk_ui, _pause_ui, _help_ui, bestiary
    panel) set `theme = ui_theme` at creation. The whole UI visibly unified
    afterwards (HUD panel, bordered rows, themed buttons).
- Trio green after batch I (sim x3 fails=0, smoke fails=0, boot clean).
- AA-polish batch J (2026-12-27):
  - Shop train row relabelled "Train ATK/DEF — Ng" (the old "+1 …" labels
    overflowed the 420px panel; verified both buttons now sit inside).
  - Player hurt tint: a red "-N" fx at the hero's tile sets `hflash["p"]`,
    the player sprite lerps toward red as it decays (same clock as foes).
  - Boss-floor sting: `_banner_floor` also plays "curse" (-2 dB) and a
    low-pitched "death" (-8 dB, 0.8) under the banner.
  - Hint-toast persistence verified end-to-end: `hint_seen` round-trips
    through meta.json (true on disk after first run, no toast on second).
- Trio green after batch J (sim x3 fails=0, smoke fails=0, boot clean).
- Soak test (2026-12-27): tests/soak.tscn/gd boots the real game headless and
  plays 4000 frames — random moves, ability presses (mage fireball incl.
  targeting), waits, interactions, forced descents every 500 frames (teleport
  to stairs + step off), and a restart after death. Catches per-frame draw /
  update regressions the 12-frame boot check cannot. Run alongside the trio:
  `godot --headless res://tests/soak.tscn` — expect "SOAK DONE" and no
  SCRIPT ERROR. First run: clean through death → restart → depth 4.
- Batch J verified visually: train row fits ("Train ATK — 50g" / "Train DEF
  — 50g" both inside the panel — the earlier "clip" was a crop artifact),
  player hurt tint (red sprite flash) and once-ever hint toast confirmed
  (hint_seen round-trips in meta.json).
- README.md added (2026-12-27): overview, run instructions, controls table,
  feature list, test commands, credits (Kenney CC0 tiles/characters, OFL
  fonts, in-repo synthesized audio — generator scripts not bundled). Stale
  icon.svg.import removed with the icon swap.
- Post-theme visual sweep: pause, perks, shop, menu, inventory all verified
  cohesive (themed panels/buttons/checks/sliders, dim covers the world).
- AA-polish batch L (2026-12-27):
  - HUD info line now carries the numbers behind the bars: "ATK D DEF D
    Gold N HP h/H MP m/M" (was ATK/DEF/Gold only).
  - Auto-equip on pickup: a weapon/armor/ring picked up with an empty slot
    equips on the spot ("You pick up X — and slip it on."); cursed pieces
    always go to the pack. Verified headless (empty slot equips, cursed does
    not). `_pickup_at` runs inside `_end_turn`, so the HUD updates as usual.
  - Mouse-tile hover: a 1px white (22% alpha) outline on the explored walkable
    tile under the cursor — a quiet promise of where a click walks. Tracked in
    `_unhandled_input` (InputEventMouseMotion, camera-relative), drawn before
    the biome tint wash.
  - Capture-harness lesson: to crop a world feature, compute its screen pos
    (tile*TS + cam, TS=48) and print tile+cam from the harness — guessing
    crops wastes runs.
- Trio green after batch L (sim x3 fails=0, smoke fails=0, soak 0 errors,
  boot clean).
- AA-polish batch M (2026-12-27):
  - Hover path preview: with no active tap-to-move queue, the faint route to
    the hovered tile is computed on mouse move (`path_preview = find_path(t)`)
    and drawn as small dim dots; a click commits and clears it. Guarded to
    runs with no panel open.
  - Foe readout on hover: `_foe_blurb(ef)` — name (★ final / BOSS — / elite
    prefix), HP a/b, ATK, ranged dmg+range, resist %, burn warning — shown in
    the shared tooltip via new `_show_tip_at(text, screen_pos)` (clamped to
    the viewport, offset clear of the cursor). Inventory/shop hovers keep
    using the anchored `_show_tip`; the mouse-motion handler returns early
    while any panel is open so it never fights them.
  - GDScript paren-count lesson: three-deep calls inside an array inside an
    append need careful counting — a parse error at "Closing ) doesn't match"
    is usually one extra close, not a missing open.
- Trio green after batch M (sim x3 fails=0, smoke fails=0, soak 0 errors,
  boot clean). Hover readout and preview dots verified in shot_hover.png.
- AA-polish batch N (2026-12-27):
  - Perk cards answer to keys 1/2/3 (was mouse-only); handled right after
    F11 in `_unhandled_input`, before the movement keys.
  - A run begins out of the dark: `_start_run` pins the wipe at full black
    and fades it over 0.7 s (the depth-change 0.85/0.5 s wipe still wins
    when a restart also changes depth — both read as a fade).
- Trio green after batch N (sim x3 fails=0, smoke fails=0, soak 0 errors,
  boot clean).
- AA-polish batch O (2026-12-27):
  - `_restore_window` now clamps a saved size to the current screen (minus
    40x70 chrome) so a window saved on a bigger monitor cannot overhang.
  - Melee ability and player swing get slight pitch variation
    (randf_range(0.92, 1.1)) like the hit sound already had — repeated
    fights stop sounding identical.
- Trio green after batch O (sim x3 fails=0, smoke fails=0, soak 0 errors,
  boot clean).
- AA-polish batch P (2026-12-27):
  - Alt-tab pauses: `Window.focus_exited` (NOT `focus_out` — that signal does
    not exist on Window in 4.8; headless boot does not exercise it, the parse
    check is the proof) opens the pause menu when a run is live and no panel
    or perk choice is up.
- Trio green after batch P (sim x3 fails=0, smoke fails=0, soak 0 errors,
  boot clean).
- AA-polish batch Q (2026-12-27) — content expansion + wall contrast:
  - WALL/FLOOR CONTRAST FIXED (user report): every biome now carries a
    `wall_tint`; the tile loop multiplies it into WALL tiles' mod colour, so
    walls read dark masonry against the light plank/sand floors. Depth 1 is
    now "Prison Halls" (was Stone Halls): wall_bars pool = the slit-window
    and brick tiles (4,2),(4,3),(9,4),(10,4), cool dark tint.
  - ATLAS COORD LESSON: tiny_dungeon.png cells are (col,row) with row 2 =
    the BROWN rubble band on the left — NOT grey planks. The grey plank
    floor is row 3 cols 0-3; grey masonry is (4,2),(4,3) and row 4 cols
    9-11. Crop single cells to a labelled sheet before trusting a coord.
  - 8 biomes now (cycle by depth): Prison Halls, Rust Caverns, Sunken Crypt,
    Frost Hollow, Verdant Deep, Deep Dark, Bone Catacombs, Infernal Pits.
    All carry prop (smoke checks) and wall_tint.
  - Items: wpn_glaive (t4), wpn_kingsblade (t5), wpn_malice (t5 cursed),
    arm_buckler (t2), arm_mithril (t4), pot_berserk/pot_aegis (6 for 25),
    ring_lore (+25% XP, hook in _gain_xp), ring_ward (foe blows -1, new
    _guard() on melee + projectile paths). WEAPON_TIERS/ARMOR_TIERS/
    SHOP_POTIONS updated; loot and shops pick them up automatically.
  - Foes: warden (Prison Warden, min 3), sentinel (Rusted Sentinel, min 7,
    res 15), shrieker (Deep Shrieker, min 8, ranged). enemy_pool is
    data-driven; bestiary follows.
  - Achievements: abyssal (depth 10), warden_bane (3 wardens) — checks in
    _check_achievements.
- Trio green after batch Q (sim x3 fails=0, smoke fails=0 incl. biome-prop
  check, soak 0 errors, boot clean). Prison Halls + Rust Caverns verified in
  shots (walls clearly darker than floors).
- AA-polish batch R (2026-12-27) — more content:
  - 4th boss: iron_jailer "The Iron Jailer" (NG+ cycle 4+, stun onhit).
    boss_for cycles, so it appears on boss depth 20+.
  - 2 hirelings: gravedigger "Gravebound Veteran" (min 6, tanky),
    charmer "Hollow Charmer" (min 5, ranged). NOTE: id "veteran" was
    rejected — it is already an achievement id; kept dicts separate but the
    name collision would confuse, hence "gravedigger".
  - 2 lore tablets (lore_jailer, lore_hollow): 12 fragments now; the true
    ending loops DB.LORE.keys() so it stays consistent.
  - tests/sim.gd hireling check moved to depth 6 (the new hirelings' min
    depths broke the old depth-4 "every hireling" assertion).
- Trio green after batch R (sim x3 fails=0, smoke fails=0, soak ran clean
  earlier in the batch; boot clean).
- Asset hunt (2026-12-27) — batch S:
  - SOURCED: full Kenney Tiny Dungeon pack (CC0, opengameart.org/sites/
    default/files/kenney_tinydungeon.zip, 98 KB) — the game's tiles came
    from this pack's tilemap; the 132 individual Tiles/*.png carry sprites
    we did not use. Cropped 7 new 16x16 RGBA sprites into assets/sprites/:
    mon_warden (97), mon_jailer (96), mon_mimic (92, tongue-out chest),
    mon_ogre (109), mon_delver (111), hire_veteran (100), hire_charmer (99).
    After copying PNGs in, run `godot --headless --editor --quit` once to
    generate .import files or res:// loads fail.
  - REWIRED: warden/iron_jailer/mimic/gravedigger/charmer now use their own
    faces (tints dropped); boss spawn and hire_from_merchant read tint with
    .get (b["tint"] crashed on tint-less bosses/hirelings — sim caught it).
  - NEW FOES: ogre (min 10, 34 hp) and delver "Hollow Delver" (min 6) — the
    lore says the monsters were delvers once; now one of them walks the halls.
  - CONSIDERED, REJECTED (style clash with Tiny Dungeon's detailed 3/4 view):
    Kenney/Roguelike 1700-tile pack (flat pastel autotile blobs,
    opengameart.org .../Roguelike%20pack.zip), 6 Color Dungeon (HorusKDI,
    6-colour minimal), CastleTileset (Duasun), Ever Rogue (Efilheim, itch —
    not downloaded), Kestrelwick packs (paid + AI-assisted listing text).
    godotlab.org/kenney.nl direct downloads still blocked (403 noai);
    OpenGameArt file URLs work fine with plain curl.
- Trio green after batch S (sim x3 fails=0, smoke fails=0, soak 0 errors).
- AA-polish batch T (2026-12-27) — equipment depth: sets, uniques:
  - Five new slots: helm, gloves, pants, boots, amulet (player dict, _equip
    slot == kind now, use_item routes them, auto-equip on pickup knows
    them, _deser_player backfills old saves). Inventory shows all eight.
  - 14 normal deep-slot items across tiers (DB.SLOT_TIERS); floor loot
    (60% per floor from depth 2) and merchant shelves stock them.
  - Boots: ice cannot slide you (player_move ice branch checks boots).
  - DB.SETS: jailer (2pc +2 DEF, 3pc foes' blows -1 via _guard),
    hollow (2pc +1 ATK, 3pc +25% XP), ember (2pc lava immunity, 3pc +15%
    crit). set_count(sid) counts worn pieces; hooks in atk_total/
    def_total/weapon_crit/_guard/_gain_xp/lava.
  - 9 set pieces + 4 uniques (set:/unique: flags). Rarity: never in shops;
    elites drop a set piece at 10%; bosses 50% (_drop_rare, uniques
    weighted when boss). _drop_rare skips owned/worn items, lays the find
    on the ground with a say() and fx.
  - Tooltips: deep-slot lines, "X set n/3 — 2pc: … · 3pc: …", "UNIQUE —
    only bosses surrender these". Inventory colours uniques gold.
  - tests/settest.tscn: headless check of slots, set maths, guard, rare
    drop, auto-equip. Harness lesson: item_at returns the FIRST item on a
    tile — clear g.items before placement tests.
  - BUG FIXED: duplicated inv_list.add_child(l) in the equip loop made
    _update_inventory error mid-call and the capture harness die after
    the hover shot (all later shots missing).
- Trio green after batch T (sim x3 fails=0, smoke fails=0, soak 0 errors,
  settest clean, boot clean). Inv UI with 8 slots verified in shot_inv.
- Batch U (2026-12-27) — third abilities + talent tree to level 20:
  - ability3 per class (key T / button above the second): warrior grit
    (heal 30%, cd 8), mage frost (Frost Nova, freeze all seen within 3.5
    for 2, 8 MP, cd 8), rogue vanish (new STATUS "evade": next 3 blows
    miss and consume a turn of it), cleric hymn (cleanse poison/burn/
    weak/stun + heal 40%, cd 10), ranger cripple (ranged 8, dmg + weak,
    5 MP, cd 6), monk still (Shielded+Regen, cd 8). use_ability3() in
    game.gd; ability3_btn + names3 in main.gd _update_ability; KEY_T.
  - TALENTS: tiers 5/10/15 choose 1 of 3 (brutal +15 crit, stonehide +2
    def/+20 maxhp, swift cd-1 / vampiric 20% melee leech, slayer +35% vs
    elite+boss, avarice +30% gold / undying once-per-floor 1 HP, double
    edge +-35%, evasive 20% dodge). Level 20 grants the class ULTIMATE
    (DB.ULTIMATES): u_warlord, u_archon (+50% spell dmg, +20 maxmp),
    u_ghost (vanish free + 4 blows +10 crit), u_sanctified (mend/hymn
    +50%, hymn cd 7), u_hawkeye (+30% vs frozen/stunned, +1 fov),
    u_stillwater (monk: still free, durations x2). Level cap 20 in
    _gain_xp; talent_queue/talent_offers mirror perk_queue; overlays:
    _show_talents/_on_talent (cards, hotkeys 1-3), talents shown before
    perks; movement guards all check talent_queue too.
  - Hooks: _set_cd (swift, warlord power_strike -2), weapon_crit
    (brutal/ghost), def_total (stonehide), _melee_attack (slayer/warlord/
    hawkeye/double_edge/vampiric), foe melee + projectiles (evasive
    20% + evade status consume + double_edge taken), _check_player_death
    (undying, undying_used reset in _gen_depth), gold pickup (avarice),
    cast_fireball + spark (archon), mend/grit/hymn (sanctified),
    bulwark (warlord atkup), player_move/wait/use_ability gates.
  - Achievement "master" (level 20). sim answers talent offers; smoke
    handles the talent overlay before the perk one; capture.gd has a
    "talent" shot. settest extended: brutal/stonehide/swift/undying/
    ultimate/all six ability3 keys verified.
  - GOTCHA: patching guards with s.replace on a SUBSTRING that also
    occurs inside a longer line double-applies — count the longer line
    FIRST or drop the redundant pattern (cost two failed heredocs).
- Trio green after batch U (sim x3 fails=0, smoke fails=0, soak 0 errors,
  settest clean, boot clean). shot_talent.png verified.
- Batch U hotfix: soft-lock after a talent pick. At 5/10/15 a level-up
  queues BOTH a talent and a perk; _on_talent showed the perks UNDER the
  still-visible talent overlay — stale cards ate the clicks and their
  handler bailed (queue empty). Fix: _on_talent hides the talent UI before
  showing perks. Smoke now asserts the talent overlay is gone when the
  perk cards appear. Trio green after the fix.
- Batch V (2026-12-28) — low-poly 3D kit for a possible future 3D
  conversion (game itself untouched, still 2D):
  - assets/models3d/: 32 GLB models + hollowking_kit.blend source +
    README.md (712 KB). Built procedurally in the user's live Blender 5.3
    via the blender MCP (primitives, joins, flat shading, Kenney palette
    materials, emissive flames/gems, alpha wraith/potion/fairy).
  - Conventions: 1 unit = 1 tile; origin centred, feet on Z=0; characters
    face -Y; heroes ~0.95 tall, boss_knight ~1.2 (game draws bosses 2x).
  - Coverage: 4 tiles (floor/wall/door/stairs), 5 props (chest/barrel/
    torch/shrine/tablet), 6 class heroes, 8 foes (rat slime bat skeleton
    orc spider wraith ogre), boss_knight, 6 items (sword potion ring gold
    scroll shield), 2 NPCs (merchant fairy).
  - Blender session notes: kit laid out in a grid at world offset (20,20)
    with a ground plane; the startup Cube was hidden (not deleted);
    camera/light moved to frame the grid; render defaults restored after
    the contact-sheet render. look() renders the USER VIEWPORT, not the
    scene camera — for off-axis shots render to a file with
    bpy.ops.render.render(write_still=True) and read the PNG.
- Batch W (2026-12-28) — 3D kit completed to full cast + Godot proof:
  - 40 more models (72 total): 15 remaining foes (crab ghost archer imp
    zombie golem hound lich warden sentinel shrieker spitter mimic herald
    goblin), 3 bosses (slime_king orc_warlord ghost_lord), 5 hirelings
    (war_hound sellsword apprentice gravedigger charmer), 16 biome tiles
    (floor+wall per biome, infernal has an ember seam, frost an ice shard).
  - GOTCHA (cost three editor scans): a .blend file anywhere in Godot's
    scanned tree makes `godot --headless --editor --quit` abort the whole
    import batch (modules/gltf blend importer errors "Blender path is
    invalid... headless mode" and the queue never runs; png/glb imports
    silently skipped). Fix: keep the source in a dot-prefixed folder —
    assets/models3d/.source/hollowking_kit.blend — Godot ignores it.
  - tests/modeltest.tscn: loads every .glb, instantiates, counts meshes
    and materials, fails on unloadable files. 72 files / 72 meshes /
    230 materials / fails=0. Godot 4 ArrayMesh materials come from
    surface_get_material(i), not get_surface_material (that's 3.x).
  - Godot side verified: editor scan clean (0 errors), game boot clean.
- Batch X (2026-12-28) — 3D view (F3), the kit's first consumer:
  - scripts/view3d.gd (Node3D): mirrors the run with the GLB kit. Tile (x,y)
    -> world (x,0,y). Explored/visible split via two MultiMeshes per tile
    kind (lit + dim material, biome tint/wall_tint on the shared materials);
    lava/ice/door/stairs as pooled instances; player/hireling/seen foes/
    merchant/fairy/shrines/tablets/ground items placed from per-model pools
    (instantiate-and-park, no churn). Camera trails the hero from the south.
    Foe model = mon_<id>, falling back to boss_<id>. Item ids mapped to the
    six item models by substring.
  - main.gd: KEY_F3 -> _toggle_view3d(); _draw early-returns while 3D is on
    (2D HUD stays on top); _on_game_changed syncs the mirror each turn.
  - tests/view3dtest.tscn: boots main, starts a run, toggles F3 on and off,
    runs turns, counts meshes (5: 4 MultiMesh + player). Headless OK.
  - Verified visually: DISPLAY=:0 shot shows warrior + slime + walls + fog;
    trio x3, smoke, soak, modeltest, boot all green (0 SCRIPT ERRORs).
  - Known v1 limits (by design): no entity facing (game has no face field),
    no orbit/zoom controls, items show generic models, elites only scale.
- Batch Y (2026-12-28) — 3D view fixes + detail pass:
  - FACING FIXED: the kit's models face +Z after glTF import (Blender -Y ->
    glTF +Z), so with rot 0 they showed their backs to the south camera —
    the user's "rotates 180 degrees". view3d now places everything with a
    default pi yaw (faces camera) and _face_rot(dir)=atan2(dir.x,dir.z):
    the hero turns to the step it took (tracked per sync), foes and
    hirelings face the hero. Verified with an isolated render (rat snout +
    warrior face/shield/sword toward the camera).
  - DETAIL: directional shadows on (tiles + entities cast), glow 0.5,
    distance fog, flickering torch OmniLight riding above the hero (offset
    toward the camera so faces catch light), camera glides (lerp in
    _process), right-drag orbits / wheel zooms via view3d._unhandled_input
    (main.gd gates its own mouse handlers while view3d_on).
  - 5 new scatter props (prop_pebbles/bones/crystals/moss/embers, kit now
    77); view3d scatters the biome's litter on 1-in-11 visible floor cells
    with a stable per-cell hash (no shimmer).
  - GOTCHA: this Godot build has NO PointLight3D (ClassDB says false);
    the class is OmniLight3D. modeltest needed one editor scan for the new
    GLBs (files=77 meshes=77 mats=236 fails=0 after).
  - main.gd mouse handlers early-return while view3d_on so 2D click-move
    and hover don't fire in 3D.
- Batch Z (2026-12-28) — 3D camera orientation + shake:
  - The camera sat on -Z looking +Z, which is 180 deg off the 2D view (2D up
    = screen up; 3D put north at the bottom). Flipped: _cam_yaw default 0
    (camera on +Z looking -Z), model default rot 0 (they face +Z = the
    camera), torch offset +Z, _pface default 0. Verified: walking north in
    3D now walks up the screen, hero seen from behind.
  - Shake: sync() used to snap cam.position every turn (_update_cam) and
    then glide; now it only moves _cam_target and the _process lerp does
    the motion (gentler, exp(-6*dt)); a real snap only on first toggle or
    when the target jumps >6 units (floor change).
- Batch AA (2026-12-28) — 3D view: occlusion + corpses:
  - Dead foes stay in game.enemies with "alive": false (the 2D renderer
    skips them and fades a corpse in main.dying); view3d now skips them too,
    which also fixes "dead enemies keep turning around" (they were placed
    and re-faced the hero every sync).
  - Wall occlusion: wall cells whose 1x1 column the camera->hero segment
    pierces are dropped from the wall MultiMeshes (_seg_hits_box, slab
    test, half-extents 0.52/0.6/0.52). A wall at the hero's feet no longer
    hides the corridor beyond; verified with a scripted wall-south-of-hero
    spot (the south wall vanishes, the floor east of the corridor shows).
- Batch BB (2026-12-28) — model detail pass + sky beyond the dungeon:
  - Rebuilt 36 of the 77 models in Blender with more geometry (heroes:
    boots/belt/buckle/pauldrons/faces/eyes + class gear; foes: ears, tusks,
    ribs, jaws, claws, wing membranes, tails, eye clusters; bosses: capes,
    spiked pauldrons, skull belts, crown jewels, wisps; props: bands, hoops,
    candles, brackets; items: fullers, prongs, seals, rivets; tiles: brick
    courses, corner chips, cracks, planks+bands+frame, stair stringers).
    Kit materials 236 -> 320. Blender gotcha: rm() the old object before
    rebuilding or the join renames to name.001 (harmless but noisy); a
    mid-batch syntax error left mon_orc deleted — re-run whole batches.
  - Sky: view3d._sky() builds a vertex-coloured dome (SurfaceTool,
    set_color not color() in Godot 4) — abyss below, plum horizon, near-black
    zenith — unshaded, unfogged, cull disabled; fog light colour matched.
    Replaces the flat black void the user called depressing.
  - Verified: contact sheet (hk_kit4.png) + in-game shots; trio x3, smoke,
    soak, modeltest 77/77 mats=320, view3dtest, boot — all green.
- Batch CC (2026-12-28) — 3-wall fade + flee rework:
  - view3d: the wall the hero backs onto (grid south, y+1) and its two
    neighbours (x±1, y+1) render through a third material, wall_fade_mat
    (alpha 0.30, no shadows), in a dedicated MultiMesh (mm_wall_fade).
    fade3 is checked before the sees/expired split, so it always fades.
    Verified with a scripted spot (wall south + floor beyond): the three
    cells go ghost-like, the corridor shows through, the rest stays solid.
  - Flee rework (game._flee_step): only goblins break and run now (and
    still pick a pocket, >=10 gold). Rats/bats used to flee below 30% HP,
    which read as "enemies run away when killed"; they now press the chase
    at any HP. DB.FLIERS deleted; sim's _flee test rewritten: wounded rat
    closes distance, goblin still gains distance, elite rat still holds.
  - Gotcha: the first vshot came out black because teleporting player["pos"]
    without game._refresh_visible() leaves stale FOV (everything renders
    unexplored-dim). Call _refresh_visible() after any scripted teleport.
  - Verified: sim x3 fails=0, smoke, soak, modeltest 77/77 mats=320,
    view3dtest meshes=9, boot 0 script errors.
- Batch DD (2026-12-28) — 3D view animation (procedural, no skeletal rigs):
  - view3d.gd grew an actor system: _actors keyed by identity ("hero",
    "e<vid>", "hire", "fairy_x_y") keep each unit's node across syncs, so a
    unit glides to its new tile (160 ms smoothstep + hop arc) instead of
    teleporting; yaw turns by shortest arc; a jump >6 tiles snaps (floor
    change). Idle style read from the model name (_idle_style): fly
    (hover+roll: bat/ghost/wraith/imp/fairy/fly/mimic), slime (squash &
    stretch), boss (slow breath), walk (bob). Melee: the game's lunge(from,to)
    signal shoves the actor on `from` 0.18 units and it settles back; fx
    "-N" on a cell punches that actor's scale; a slain foe (alive:false,
    still in game.enemies) flattens + sinks 350 ms, then _release frees the
    node. Signals re-wired per Game object (_wire, is_instance_valid guard).
  - New check tests/animmtest.tscn: glide (mid-move sampled, arrival checked),
    idle bob (phase forced to peak, y range over 900 ms real time — frame
    counts lie headless because it runs faster than 60 fps), death sink and
    release. Fails=0.
  - Verified: sim x3, smoke, soak, modeltest, view3dtest, animmtest, boot —
    all green, 0 script errors.
- Batch EE (2026-12-28) — health bars over foes in the 3D view:
  - Every visible foe gets one overhead bar: a single ArrayMesh per bar
    (dark plate quad + left-anchored fill quad, vertex colours, one
    SurfaceTool commit) so the fill always draws over the plate — two
    separate transparent quads sorted unpredictably (the plate landed on
    top of thin fills). Material: unshaded, vertex colour as albedo,
    alpha transparency, no depth test, cull disabled, fog off. Bar height
    from the model's mesh tops (_model_top; Node3D.get_aabb is a Godot 3
    API and does not exist in 4). _set_bar rebuilds the mesh only when the
    ratio changes; green >50%, amber >25%, red below; hidden on death and
    freed with the actor. Hero/hireling/fairy get no bar (bar flag on
    _actor).
  - Debugging notes worth keeping: albedo colours are linear, screenshots
    sRGB — scan for bars with sRGB-converted thresholds (green fill ~
    (148,239,161), amber ~ (252,208,120)), the linear values find nothing;
    and headless frame counts are not wall time (animmtest waits are now
    Time-based).
  - Verified: sim x3, smoke, soak, modeltest, view3dtest, animmtest, boot —
    all green; three windowed shots confirm green (rat 75%) and amber
    (orc 30%) fills over the heads, camera-aligned.
- Batch FF (2026-12-28) — menu polish: ability icons, hover tooltips, help rebuild:
  - `scripts/ability_icon.gd`: one 18x18 vector glyph per ability id drawn in
    _draw (18 abilities), no image files; a child Control of each ability
    button (Button subclasses cannot call super._draw — "hasn't been defined"
    parse error — so the icon is a child node, not an override).
  - `DB.ABILITIES` (db.gd): name/desc/mp/cd for all 18 abilities, the single
    source for button labels, tooltips and menutest's cross-check against
    DB.CLASSES. `_update_ability` now delegates to `_ability_slot` (name +
    "(N MP)" on the face, wait dimmed via modulate instead of disabled so the
    tooltip still answers on cooldown).
  - Hover tooltips: `_ability_tip` (plain text — `tip_label` is a Label, not a
    RichTextLabel, so BBCode showed as raw brackets) and `_show_tip_above`
    (above the button, right-aligned).
  - Help (H) rebuilt: `_menu_panel` (bordered dark StyleBoxFlat), two columns —
    CONTROLS key rows (keys in warm colour, 158px column) and THE DESCENT
    rules. Pause gained the same panel behind it. Both overlays were added to
    `main` (a Node2D) and drew UNDER the UI CanvasLayer — the HUD painted over
    them; they now go on `ui_layer`.
  - Ability buttons: text left-aligned with 32px left padding (StyleBoxFlat
    duplicate per state; `set_content_margin(SIDE_LEFT, …)` — there is no
    set_content_margin_left in Godot 4.8), widths 250/240/238 so the longest
    names fit.
  - New permanent test `tests/menutest.tscn` (headless): every class ability
    has a DB entry with all fields, every tooltip builds, every icon draws,
    help panel holds both sections and key rows, every button has icon+text.
  - Environment gotcha: while the desktop session is LOCKED (loginctl
    LockedHint=yes) the compositor hands Godot a black surface — every windowed
    screenshot is pure black even for a plain ColorRect, and SubViewport
    readback is null headless. Wait for unlock or verify programmatically.
  - Verified: sim x3 (+17 more runs after one unreproduced single fails=1 —
    the FAIL line was not captured, grep filtered it; if it recurs, capture
    full output), smoke, soak, modeltest 77/77, view3dtest, animmtest,
    menutest, boot — green. Windowed shots: help two-column, mage and warrior
    ability rows with icons, frost tooltip, pause panel.
- Batch GG (2026-12-28) — 3D view: calmer walking, stable shadows:
  - "Shadow constantly changes back and forth" was the real shadow maps:
    actors cast shadows, and the torch is an OmniLight3D that rides with the
    hero — every foe's shadow flipped sides as the torch moved and warped as
    the hop lifted the body. Fix: actor models cast no shadow at all
    (_shadow(n, false)); each actor lays a soft blob shadow instead — a fan
    mesh, vertex-alpha faded at the rim, shared mesh+material, lying flat at
    y=0.155 (the floor slabs run 0..0.14, so a disc at 0.02 was buried),
    shrinking as the body hops. The blob fades with the dying sink and is
    freed with the actor. Static wall/torch shadows are unchanged.
  - Wobbly walk: the hop halved (0.10 -> 0.05) and the idle breath slowed
    and shallowed (sin*2.4*0.03 -> sin*1.7*0.02). animmtest pins the breath
    frequency for its peak-forcing, so it moved to 1.7 with the code.
  - Gotcha: an animmtest-style "force the phase" test must use the SAME
    frequency constant as the animation; a silent frequency change turned a
    pass into "no idle bob (range 0.0052)" with the old number frozen in the
    message until both sides moved together.
  - Verified: view3dtest, animmtest (now also asserts the foe's shadow disc
    exists at y=0.155), full sweep green, windowed shots: wall-flip shadow
    gone, blob visible under a foe out of the torch flare.
- Batch HH (2026-12-28) — 3D shadows, take two (user's call): the player
  liked the real shadow under the character, so the blob discs are gone and
  actors cast real shadows again. The flip they actually saw was the hero
  model turning to face each step (sync set _pface from the step delta),
  swinging its shadow side to side. The hero now always faces the camera
  (rot 0.0); foes still turn to face the player, which is wanted. Verified:
  view3dtest, animmtest (blob assertion removed), full sweep green, windowed
  shot: hero faces camera mid-walk, shadow fixed.
- Batch HH correction (2026-12-28) — the player wanted the hero turning
  after all: it turns to face the step it just took and holds that face
  until the next step (the _pface/_last_pp step-delta logic, restored).
  Probed: east step -> ry=pi/2, held through idle and further east steps,
  south-east step -> ry~1.107. Real shadows kept.
- Batch HH, second correction (2026-12-28) — the one-side swing on each
  step: _actor set rfrom from a["ry"], but nothing ever wrote ry back, so
  every step re-animated from the spawn facing first and then over to the
  new one. _animate_actors now writes a["ry"] each frame (and a teleport
  cuts the turn to the new facing). animmtest gained a facing check: a step
  in the same direction must never drop ry below the settled facing.
- Batch HH, third note (2026-12-28) — "still swings south going north" was
  the PRE-fix build: a running game does not reload edited scripts, and the
  old ry-never-written-back bug replays the whole south->north swing on
  EVERY step, which is exactly that symptom. Probed the fixed code with real
  key input: four north steps turn once (180 deg) then hold -3.14 exactly;
  a north/south/east sweep turns shortest-path every time. One hygiene fix
  found on the way: ry now normalised to [-PI, PI] each frame (a 180-degree
  flip used to drift it a further -2PI per turn). animmtest, view3dtest green.
- Batch HH, fourth note (2026-12-28) — root cause of "turns on every move,
  shadow sweeps": the glide/turn used a smoothstep restarted at every step
  (t0 = now). When steps arrive faster than the glide, each restart zeroed
  the easing velocity, so walking stalled and jerked per step and the turn
  replayed. Replaced with exponential smoothing toward a target (pos/ yaw +
  ytarget): a new step only retargets, velocity is never reset; a soft lift
  fades with the remaining distance. Verified with 110ms-spaced rapid steps:
  no backward position samples, no yaw reversals. Also fixed: facing is no
  longer computed from a multi-tile jump (floor change/respawn), and ry is
  normalised each frame. Windowed screenshot unavailable while the desktop
  session was locked again (black readback); numeric probes + full sweep
  green.
- Batch HH, fifth note (2026-12-28) — "snaps south going north": found a
  real state bug — on a new run or floor change _last_pp still held the
  previous floor's coordinates, so the first sync derived _pface from a
  bogus delta between unrelated tiles (could point south) and the hero
  turned that way briefly. Now a new game object resets _pface to 0 (camera)
  and floor-change jumps never derive facing. Simulated the smoothing
  algorithm numerically: shortest-path turns only, no full spins possible.
  Could not reproduce a south-facing frame in any harness; full sweep green.
- Batch HH, sixth note (2026-12-28) — the instant south snap: on stairs or a
  new run the old code derived _pface from the previous floor's coordinates
  (position jumps could be under the 6-tile guard), and the teleport branch
  then set yaw instantly to that bogus facing. Facing is now driven only by
  real steps (<=2.5 tiles); floor changes are detected by g.depth (keep the
  current face), and a new run (depth dropping back to 1, or a new game
  object) resets the face to the camera. KEY_UP mapping verified (0,-1) =
  world north, no inversion in 3D mode. Full sweep green; animmtest's elite
  foe scale flake fixed by comparing against the actor's own scale.
- Batch HH, seventh note (2026-12-28) — "shadow snaps back south" was the
  carried torch: sync() moved it to the target tile at once, while the hero
  glided, so a northbound hero could be south of the light and cast its shadow
  back south. _process now places the torch relative to the hero's animated
  position (offset +0.7 Z), after actor smoothing. Offscreen SubViewport
  captures confirmed the torch and hero move together. animmtest gained a
  carried-torch regression check; five runs green. Full sweep green, boot has
  zero SCRIPT ERROR lines.
- Batch HH, eighth note (2026-12-28) — requested the shadow to turn with the
  hero's travel direction. The carried torch now stays 0.7 units behind the
  hero's animated forward vector (sin/cos of its smoothed yaw), so the real
  shadow points along the facing and rotates smoothly as the hero turns. The
  fixed directional light remains for scene lighting. Offscreen north/south
  captures showed the shadow changing direction; animmtest checks the torch
  against the animated position and facing. Full sweep green, boot zero
  SCRIPT ERROR lines.
- Improvement batch (2026-12-30) — requested content and usability pass:
  - Enemy intents persist and are shown in 2D labels/tooltips and camera-facing
    3D labels; boss forms are included in both readouts. Cache and watch-rune
    events have distinct 2D/3D presentation and interaction hints.
  - Cursed item tooltips include their statistical trade-offs. The shop shows
    both companion slots, unlocks slot two at level 6, and both companions are
    animated and drawn in 2D/3D with independent health/ghost state.
  - Onboarding is a non-modal first-run hint so it cannot freeze a new run.
    Pause has a persistent key-binding editor; text scale, contrast, reduced
    motion, colorblind bars, and 3D accessibility settings are applied live.
  - Verified: sim x3, smoke, save_safety, accessibility, view3dnavtest,
    view3dtest, soak, modeltest, animmtest, menutest, and boot all have zero
    assertion failures. Balance report regenerated for 54 runs. Headless draw
    calls are not visual verification; 3D tests retain Godot dummy-renderer
    shutdown leak diagnostics despite their zero-failure result.
  - Follow-up fixes: JSON settings now restore numeric key bindings correctly;
    obsolete Godot 3 fog flags were removed, and animation/menu tests use
    deterministic fixtures and proper redraw signaling. The final sweep again
    reported zero assertion failures in every test, including animmtest; the
    54-run balance report was regenerated successfully.
- Camera follow-up (2026-12-30): automatic wall backoff was removed because it
  zoomed the camera when the hero was next to the south wall. The camera now
  keeps its requested orbit distance, while the existing eased wall transparency
  handles occlusion; manual wheel zoom remains available. `view3dnavtest`,
  `view3dtest`, `animmtest`, `smoke`, and boot passed after the change.
- Wall visibility follow-up (2026-12-30): faded wall alpha increased from 0.16
  to 0.30 so nearby blocks remain readable but transparent. Walls touching the
  hero fade, and when the hero is against a south wall its left and right
  neighbours fade as a three-block group. Added a numeric regression test for
  all three cells; `view3dnavtest`, `view3dtest`, `animmtest`, and boot passed.
- Graphics upgrade (2026-12-30): re-exported all 77 GLBs from Blender's
  `assets/models3d/.source/hollowking_kit.blend` with metal/wood/stone/slime
  roughness, metallic and emission improvements. Export-only origin reset kept
  every GLB node transform and POSITION bound identical to the prior files;
  Blender source transforms were restored after each export. `view3d.gd` now
  has softer directional/fill lighting, a warmer shorter torch shadow, smoother
  wall alpha easing, and brighter lava/ice materials. `ability_icon.gd` uses
  procedural outlined glyphs and highlights; particles have halo/core/spark
  layers, vignettes have smoother gradients and a biome cast, and `DB.BIOMES`
  has a more distinct palette. `tests/capture.tscn` now includes a 3D shot and
  cleans up before quitting. Final modeltest (77 files, fails=0),
  view3dnavtest, view3dtest, animmtest, smoke and boot passed; visual shots are
  `/tmp/opencode/shot_*.png`. sim, menutest, modeltest (77 files),
  view3dnavtest, view3dtest, animmtest, smoke and boot passed. Godot still
  prints known renderer shutdown leak diagnostics after 3D tests/captures
  despite zero assertion failures.
  GOTCHA: Godot 4 `StandardMaterial3D` uses `metallic_specular`, not the old
  `specular` property (which emits a remapping warning).
- Detail pass (2026-12-30): all 77 GLBs now use three-segment Blender bevel
  modifiers (`width=0.012`) exported with `export_apply=True`; the editable
  source is `assets/models3d/.source/hollowking_kit.blend`. Exported GLB
  triangles increased from 11,046 to 184,064 (6,433 base polygons to 95,250
  evaluated polygons). Node translation, rotation, scale, and matrix signatures
  match the pre-detail backup for every model. Beveling intentionally changes
  POSITION bounds slightly, so the earlier identical-bounds statement applies
  only to the preceding material pass. `modeltest`, `view3dnavtest`, `view3dtest`,
  `animmtest`, `smoke`, and boot passed; `capture.tscn` generated 20 review
  shots, including `/tmp/opencode/shot_view3d.png`. Godot still prints its known
  renderer shutdown leak diagnostics after 3D tests and captures.
- Animation pass (2026-12-30): `assets/models3d/.source/hollowking_kit_animated.blend`
  preserves the original kit and adds looping idle motion to 41 models plus
  walk/attack shape-key animations to the six heroes. The original
  `hollowking_kit.blend` is unchanged. `modeltest` (77 files, fails=0) and
  headless boot passed. Git repository initialized on `main`.
