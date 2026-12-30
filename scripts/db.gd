extends Node
## Central data: tiles, classes, items, enemies. Pure data + tiny helpers.

const TILE := 16

# Tile types
enum T { WALL = 0, FLOOR = 1, DOOR = 2, LAVA = 3, ICE = 4 }

# Atlas coords (col,row) into assets/tiles/tiny_dungeon.png (12 cols, 16px)
const ATLAS := {
	"floor_stone": [Vector2i(0,3), Vector2i(1,3), Vector2i(2,3), Vector2i(3,3)],
	"floor_sand":  [Vector2i(0,4), Vector2i(1,4), Vector2i(2,4), Vector2i(3,4), Vector2i(4,4), Vector2i(5,4)],
	"wall_gray":   [Vector2i(4,2), Vector2i(4,3), Vector2i(9,4), Vector2i(10,4), Vector2i(11,4)],
	"wall_brown":  [Vector2i(0,0), Vector2i(1,0), Vector2i(0,1), Vector2i(1,1)],
	"wall_bars":  [Vector2i(4,2), Vector2i(4,3), Vector2i(9,4), Vector2i(10,4)],
}

# Biomes cycle by depth. floor/wall variant pools + tint.
const BIOMES := [
	{"name": "Prison Halls",  "floor": "floor_stone", "wall": "wall_bars",  "tint": Color(0.76,0.86,1.00), "prop": "pebbles",  "wall_tint": Color(0.52,0.60,0.78)},
	{"name": "Rust Caverns",  "floor": "floor_sand",  "wall": "wall_brown", "tint": Color(1.00,0.82,0.58), "prop": "bones",    "wall_tint": Color(0.70,0.46,0.30)},
	{"name": "Sunken Crypt",  "floor": "floor_sand",  "wall": "wall_gray",  "tint": Color(0.52,0.84,0.88), "prop": "crystals", "wall_tint": Color(0.34,0.56,0.66)},
	{"name": "Frost Hollow",  "floor": "floor_stone", "wall": "wall_gray",  "tint": Color(0.68,0.88,1.00), "prop": "crystals", "wall_tint": Color(0.50,0.70,0.94)},
	{"name": "Verdant Deep",  "floor": "floor_stone", "wall": "wall_brown", "tint": Color(0.64,0.96,0.66), "prop": "moss",     "wall_tint": Color(0.40,0.60,0.38)},
	{"name": "Deep Dark",     "floor": "floor_stone", "wall": "wall_gray",  "tint": Color(0.62,0.58,0.90), "prop": "moss",     "wall_tint": Color(0.36,0.32,0.54)},
	{"name": "Bone Catacombs","floor": "floor_sand",  "wall": "wall_brown", "tint": Color(0.96,0.90,0.72), "prop": "bones",    "wall_tint": Color(0.64,0.56,0.44)},
	{"name": "Infernal Pits", "floor": "floor_sand",  "wall": "wall_brown", "tint": Color(1.00,0.52,0.32), "prop": "embers",   "wall_tint": Color(0.72,0.30,0.20)},
]

# ---- Status effects ----
# Stored per-entity as st: { id: {"t": turns_left, "p": power} }.
# dot = damage per turn, hot = heal per turn, skip = loses its action,
# atk/def = stat modifier (power), atkdown = reduces attack.
const STATUS := {
	"poison": {"name":"Poisoned",  "dot":1, "color":Color(0.45,0.85,0.30), "marker":Color(0.40,0.90,0.30)},
	"burn":   {"name":"Burning",   "dot":1, "color":Color(1.00,0.55,0.15), "marker":Color(1.00,0.60,0.20)},
	"freeze": {"name":"Frozen",    "skip":true, "color":Color(0.60,0.85,1.0), "marker":Color(0.60,0.85,1.0)},
	"stun":   {"name":"Stunned",   "skip":true, "color":Color(0.95,0.95,0.30), "marker":Color(0.95,0.95,0.30)},
	"regen":  {"name":"Regrowth",  "hot":1, "color":Color(0.40,1.00,0.50), "marker":Color(0.40,1.00,0.50)},
	"atkup":  {"name":"Empowered", "atk":true, "color":Color(1.00,0.80,0.30), "marker":Color(1.00,0.80,0.30)},
	"defup":  {"name":"Shielded",  "def":true, "color":Color(0.50,0.70,1.0), "marker":Color(0.50,0.70,1.0)},
	"weak":   {"name":"Weakened",  "atkdown":true, "color":Color(0.70,0.50,0.85), "marker":Color(0.70,0.50,0.85)},
	"torch":  {"name":"Torchlit",  "color":Color(1.00,0.75,0.30), "marker":Color(1.00,0.75,0.30)},
	"evade":  {"name":"Vanished",  "color":Color(0.60,0.62,0.85), "marker":Color(0.60,0.62,0.85)},
}

# ---- Classes ----
## The eighteen abilities, three per class (one per button slot): the name on
## the button, the one line the hover tooltip tells, the mana cost and the
## cooldown in turns. Costs and cooldowns match game.gd's use_ability*.
const ABILITIES := {
	"power_strike": {"name":"Power Strike",   "desc":"Raise your weapon: the next blow you land strikes for x2.5.", "mp":0, "cd":4},
	"fireball":     {"name":"Fireball",       "desc":"A ball of fire in the aimed direction burns every foe in its line.", "mp":5, "cd":0},
	"poison":       {"name":"Venom Blade",    "desc":"Coat your blade in venom: the foe you strike next is poisoned.", "mp":0, "cd":4},
	"mend":         {"name":"Mend",           "desc":"Holy light closes your wounds: heal 40% of your maximum HP.", "mp":6, "cd":0},
	"volley":       {"name":"Volley",         "desc":"A fan of arrows hits every foe within bow's reach.", "mp":0, "cd":3},
	"flurry":       {"name":"Flurry",         "desc":"Two quick blows on the foe beside you.", "mp":0, "cd":3},
	"bulwark":      {"name":"Bulwark",        "desc":"Plant your shield: Shielded x3 — blows glance off for three turns.", "mp":0, "cd":5},
	"spark":        {"name":"Chain Spark",    "desc":"Lightning leaps through every foe near the first one.", "mp":6, "cd":4},
	"smoke":        {"name":"Smoke Bomb",     "desc":"A smoke pellet staggers nearby foes and leaves them Weakened.", "mp":0, "cd":4},
	"purge":        {"name":"Purge",          "desc":"Wash your afflictions away with holy light.", "mp":0, "cd":5},
	"triple":       {"name":"Triple Shot",    "desc":"Three arrows loosed in a heartbeat at the nearest foe.", "mp":0, "cd":4},
	"palm":         {"name":"Quiet Palm",     "desc":"A quiet palm to the chest stuns the nearest foe.", "mp":0, "cd":5},
	"grit":         {"name":"Iron Grit",      "desc":"Grit your teeth: heal 30% of your maximum HP.", "mp":0, "cd":8},
	"frost":        {"name":"Frost Nova",     "desc":"Frost cracks the air: every nearby foe stands frozen for 2 turns.", "mp":8, "cd":8},
	"vanish":       {"name":"Vanish",         "desc":"Step into your own shadow: the next three blows miss you.", "mp":0, "cd":9},
	"hymn":         {"name":"Hymn",           "desc":"A hymn cleanses every affliction and heals 40% of your maximum HP.", "mp":0, "cd":10},
	"cripple":      {"name":"Crippling Shot", "desc":"A shot at range 8 wounds the nearest foe and leaves it Weakened.", "mp":5, "cd":6},
	"still":        {"name":"Still Water",    "desc":"Still water settles over you: Shielded and Regen for two turns.", "mp":0, "cd":8},
}

const CLASSES := {
	"warrior": {
		"name": "Warrior", "sprite": "player_warrior",
		"hp": 34, "mp": 8, "atk": 6, "def": 4, "fov": 8,
		"ability": "power_strike", "ability2": "bulwark", "ability3": "grit", "desc": "Power Strike: next hit x2.5 (cd 4) · Bulwark: Shielded ×3 (cd 5) · Iron Grit: heal 30% (cd 8) [T]",
	},
	"mage": {
		"name": "Mage", "sprite": "player_mage",
		"hp": 22, "mp": 24, "atk": 4, "def": 2, "fov": 9,
		"ability": "fireball", "ability2": "spark", "ability3": "frost", "desc": "Fireball: ranged blast (5 MP) · Chain Spark: lightning to all nearby foes (6 MP) · Frost Nova: freeze all nearby (8 MP, cd 8) [T]",
	},
	"rogue": {
		"name": "Rogue", "sprite": "player_rogue",
		"hp": 26, "mp": 12, "atk": 5, "def": 3, "fov": 9,
		"ability": "poison", "ability2": "smoke", "ability3": "vanish", "desc": "Venom Blade: poison a foe (cd 4) · Smoke Bomb: Weaken nearby foes (cd 4) · Vanish: next 3 blows miss you (cd 9) [T]",
	},
	"cleric": {
		"name": "Cleric", "sprite": "player_cleric",
		"hp": 28, "mp": 18, "atk": 5, "def": 3, "fov": 8,
		"ability": "mend", "ability2": "purge", "ability3": "hymn", "desc": "Mend: heal yourself (6 MP) · Purge: cleanse negative effects (cd 5) · Hymn: cleanse all + heal 40% (cd 10) [T]",
	},
	"ranger": {
		"name": "Ranger", "sprite": "player_rogue",
		"hp": 26, "mp": 10, "atk": 5, "def": 3, "fov": 10,
		"ability": "volley", "ability2": "triple", "ability3": "cripple", "desc": "Volley: hit all foes nearby (cd 3) · Triple Shot: 3 arrows, nearest foe (cd 4) · Crippling Shot: wound and Weaken at range (5 MP, cd 6) [T]",
	},
	"monk": {
		"name": "Monk", "sprite": "player_warrior",
		"hp": 30, "mp": 14, "atk": 7, "def": 2, "fov": 8,
		"ability": "flurry", "ability2": "palm", "ability3": "still", "desc": "Flurry: two quick blows (cd 3) · Quiet Palm: stun the nearest foe (cd 5) · Still Water: Shielded + Regen (cd 8) [T]",
	},
}

# ---- Items ----
# kind: weapon | armor | potion | gold | chest
const ITEMS := {
	# weapons (atk, tier, crit%)
	"wpn_dagger":    {"kind":"weapon","name":"Dagger","atk":2,"tier":1,"crit":10,"sprite":"wpn_dagger"},
	"wpn_sword":     {"kind":"weapon","name":"Sword","atk":4,"tier":2,"crit":5,"sprite":"wpn_sword"},
	"wpn_saber":     {"kind":"weapon","name":"Saber","atk":5,"tier":2,"crit":10,"sprite":"wpn_saber"},
	"wpn_blade":     {"kind":"weapon","name":"Blade","atk":6,"tier":3,"crit":5,"sprite":"wpn_blade"},
	"wpn_axe":       {"kind":"weapon","name":"Axe","atk":7,"tier":3,"crit":5,"sprite":"wpn_axe"},
	"wpn_hammer":    {"kind":"weapon","name":"Warhammer","atk":9,"tier":4,"crit":0,"sprite":"wpn_hammer"},
	"wpn_battleaxe": {"kind":"weapon","name":"Battleaxe","atk":8,"tier":4,"crit":10,"sprite":"wpn_battleaxe"},
	"wpn_goldsword": {"kind":"weapon","name":"Gilded Blade","atk":10,"tier":5,"crit":10,"sprite":"wpn_goldsword"},
	"wpn_staff":     {"kind":"weapon","name":"Staff","atk":3,"tier":1,"crit":0,"sprite":"wpn_staff","mp":6},
	"wpn_crystalstaff":{"kind":"weapon","name":"Crystal Staff","atk":5,"tier":3,"crit":0,"sprite":"wpn_crystalstaff","mp":12},
	"wpn_spear":     {"kind":"weapon","name":"Spear","atk":6,"tier":3,"crit":5,"sprite":"wpn_spear"},
	"wpn_glaive":    {"kind":"weapon","name":"Glaive","atk":9,"tier":4,"crit":10,"sprite":"wpn_spear","tint":Color(0.75,0.80,0.95)},
	"wpn_kingsblade":{"kind":"weapon","name":"King's Blade","atk":12,"tier":5,"crit":5,"sprite":"wpn_goldsword","tint":Color(0.80,0.85,1.00)},
	"wpn_malice":    {"kind":"weapon","name":"Malice","atk":13,"tier":5,"crit":10,"sprite":"wpn_goldsword","tint":Color(0.55,0.22,0.38),"cursed":true,
		"mods":{"def":-2,"fov":-1},"tradeoff":"-2 DEF and -1 vision while worn"},
	# armor (def, tier)
	"arm_shield":    {"kind":"armor","name":"Old Shield","def":2,"tier":1,"sprite":"arm_shield"},
	"arm_buckler":   {"kind":"armor","name":"Buckler","def":3,"tier":2,"sprite":"arm_shield","tint":Color(0.85,0.7,0.45)},
	"arm_mithril":   {"kind":"armor","name":"Mithril Mail","def":5,"tier":4,"sprite":"arm_shield","tint":Color(0.70,0.85,1.00)},
	"arm_chain":     {"kind":"armor","name":"Chain Mail","def":4,"tier":3,"sprite":"arm_shield"},
	"arm_plate":     {"kind":"armor","name":"Plate Armor","def":7,"tier":5,"sprite":"arm_shield"},
	# cursed gear: strong, but binds its slot until cleansed (scroll or shrine)
	"wpn_gloomblade":{"kind":"weapon","name":"Gloomblade","atk":11,"tier":4,"crit":15,"sprite":"wpn_blade","cursed":true,
		"mods":{"def":-2,"fov":-1},"tradeoff":"-2 DEF and -1 vision while worn"},
	"wpn_runeshard":{"kind":"weapon","name":"Runeshard","atk":8,"tier":4,"crit":5,"res_shred":25,"sprite":"wpn_blade","tint":Color(0.7,0.5,1.0)},
	"arm_dreadmail": {"kind":"armor","name":"Dread Mail","def":8,"tier":5,"sprite":"arm_shield","cursed":true,
		"mods":{"atk":-2,"fov":-1},"tradeoff":"-2 ATK and -1 vision while worn"},
	# potions
	"pot_red":   {"kind":"potion","name":"Healing Potion","sprite":"pot_red","heal":0.5},
	"pot_blue":  {"kind":"potion","name":"Mana Potion","sprite":"pot_blue","mana":0.6},
	"pot_green": {"kind":"potion","name":"Elixir of Strength","sprite":"pot_green","buff":"atkup","amount":3,"turns":40},
	"pot_clear": {"kind":"potion","name":"Elixir of Stone","sprite":"pot_clear","buff":"defup","amount":3,"turns":40},
	"pot_berserk":{"kind":"potion","name":"Elixir of Fury","sprite":"pot_red","buff":"atkup","amount":6,"turns":25},
	"pot_aegis": {"kind":"potion","name":"Elixir of Aegis","sprite":"pot_clear","buff":"defup","amount":6,"turns":25},
	# misc
	"gold":      {"kind":"gold","name":"Gold","sprite":"item_gem"},
	"chest":     {"kind":"chest","name":"Chest","sprite":"item_chest"},
	"key":       {"kind":"key","name":"Vault Key","sprite":"item_gem"},
	"torch":     {"kind":"tool","name":"Torch","sprite":"torch","light":3,"turns":70},
	"wand":      {"kind":"tool","name":"Wand of Sparks","sprite":"wand","dmg":12,"range":7},
	"scroll":    {"kind":"tool","name":"Scroll of Remove Curse","sprite":"pot_clear"},
	"scroll_map":  {"kind":"tool","name":"Cartographer's Scroll","sprite":"item_gem"},
	"scroll_blink":{"kind":"tool","name":"Scroll of Blink","sprite":"pot_blue"},
	"shard_echo":{"kind":"tool","name":"Echo Shard","sprite":"item_gem","tint":Color(0.5,0.95,0.9),"price":70},
	"fairy_bless":{"kind":"tool","name":"Fairy Blessing","sprite":"pot_red"},
	# deeper slots: helm, gloves, pants, boots, amulet (boots grip the ice)
	"itm_helm_cap":   {"kind":"helm","name":"Leather Cap","def":1,"tier":1,"sprite":"item_gem","tint":Color(0.70,0.55,0.40)},
	"itm_helm_iron":  {"kind":"helm","name":"Iron Helm","def":2,"tier":3,"sprite":"item_gem","tint":Color(0.65,0.70,0.80)},
	"itm_helm_war":   {"kind":"helm","name":"War Crown","def":3,"atk":1,"tier":5,"sprite":"item_gem","tint":Color(0.90,0.75,0.30)},
	"itm_glove_wraps":{"kind":"gloves","name":"Hand Wraps","atk":1,"tier":1,"sprite":"item_gem","tint":Color(0.80,0.70,0.50)},
	"itm_glove_gaunt":{"kind":"gloves","name":"Gauntlets","atk":2,"tier":3,"sprite":"item_gem","tint":Color(0.60,0.65,0.75)},
	"itm_glove_found":{"kind":"gloves","name":"Founder's Gloves","atk":3,"tier":5,"sprite":"item_gem","tint":Color(0.85,0.60,0.35)},
	"itm_pant_leather":{"kind":"pants","name":"Leather Breeches","def":1,"tier":1,"sprite":"item_gem","tint":Color(0.60,0.45,0.35)},
	"itm_pant_chain": {"kind":"pants","name":"Chain Leggings","def":2,"tier":3,"sprite":"item_gem","tint":Color(0.60,0.65,0.72)},
	"itm_pant_plate": {"kind":"pants","name":"Plate Legs","def":3,"tier":5,"sprite":"item_gem","tint":Color(0.75,0.78,0.85)},
	"itm_boot_soft":  {"kind":"boots","name":"Soft Boots","tier":1,"sprite":"item_gem","tint":Color(0.55,0.45,0.40)},
	"itm_boot_iron":  {"kind":"boots","name":"Iron Boots","def":1,"tier":3,"sprite":"item_gem","tint":Color(0.55,0.60,0.70)},
	"itm_boot_way":   {"kind":"boots","name":"Wayfarer Boots","def":2,"tier":5,"sprite":"item_gem","tint":Color(0.50,0.70,0.55)},
	"itm_amu_bone":   {"kind":"amulet","name":"Bone Charm","def":1,"tier":2,"sprite":"item_gem","tint":Color(0.85,0.82,0.70)},
	"itm_amu_jade":   {"kind":"amulet","name":"Jade Amulet","def":1,"tier":4,"sprite":"item_gem","tint":Color(0.40,0.85,0.55)},
	# set pieces: rare — elites and their kin drop them, shops never stock them
	"itm_helm_warden":{"kind":"helm","name":"Jailer's Helm","def":3,"tier":4,"set":"jailer","sprite":"item_gem","tint":Color(0.50,0.58,0.80)},
	"itm_glove_warden":{"kind":"gloves","name":"Jailer's Manacles","atk":3,"tier":4,"set":"jailer","sprite":"item_gem","tint":Color(0.50,0.58,0.80)},
	"itm_boot_warden":{"kind":"boots","name":"Jailer's Greaves","def":2,"tier":4,"set":"jailer","sprite":"item_gem","tint":Color(0.50,0.58,0.80)},
	"itm_amu_hollow": {"kind":"amulet","name":"Hollow Signet","def":2,"tier":5,"set":"hollow","sprite":"item_gem","tint":Color(0.75,0.50,0.90)},
	"itm_pant_hollow":{"kind":"pants","name":"Hollow Leggings","def":3,"tier":5,"set":"hollow","sprite":"item_gem","tint":Color(0.75,0.50,0.90)},
	"itm_helm_hollow":{"kind":"helm","name":"Hollow Diadem","def":3,"atk":1,"tier":5,"set":"hollow","sprite":"item_gem","tint":Color(0.75,0.50,0.90)},
	"itm_boot_ember": {"kind":"boots","name":"Ember Step","def":1,"tier":4,"set":"ember","sprite":"item_gem","tint":Color(0.95,0.50,0.20)},
	"itm_glove_ember":{"kind":"gloves","name":"Ember Grip","atk":2,"tier":4,"set":"ember","sprite":"item_gem","tint":Color(0.95,0.50,0.20)},
	"itm_amu_ember":  {"kind":"amulet","name":"Ember Heart","def":1,"tier":4,"set":"ember","sprite":"item_gem","tint":Color(0.95,0.50,0.20)},
	# uniques: rarer still — only bosses surrender them
	"uni_kingsplitter":{"kind":"weapon","name":"Kingsplitter","atk":14,"tier":5,"crit":15,"unique":true,"sprite":"wpn_goldsword","tint":Color(0.90,0.30,0.35)},
	"uni_aegis":      {"kind":"armor","name":"Aegis of the Deep","def":9,"tier":5,"unique":true,"sprite":"arm_shield","tint":Color(0.40,0.70,0.90)},
	"uni_sovereign":  {"kind":"amulet","name":"The Sovereign Eye","def":2,"atk":2,"tier":5,"unique":true,"sprite":"item_gem","tint":Color(0.95,0.85,0.30)},
	"uni_stalker":    {"kind":"boots","name":"Stalker's Footsteps","def":2,"tier":5,"unique":true,"sprite":"item_gem","tint":Color(0.40,0.90,0.60)},
	# rings: third equipment slot, passive bonuses (sprite item_gem + tint)
	"ring_power":{"kind":"ring","name":"Ring of Power","atk":2,"price":80,"sprite":"item_gem","tint":Color(1.0,0.45,0.4)},
	"ring_sight":{"kind":"ring","name":"Ring of Sight","fov":2,"price":80,"sprite":"item_gem","tint":Color(0.45,0.9,1.0)},
	"ring_greed":{"kind":"ring","name":"Ring of Greed","gold":30,"price":90,"sprite":"item_gem","tint":Color(1.0,0.85,0.3)},
	"ring_keen": {"kind":"ring","name":"Ring of Precision","crit":15,"price":85,"sprite":"item_gem","tint":Color(0.8,0.5,1.0)},
	"ring_ember": {"kind":"ring","name":"Ring of the Ember Ward","price":110,"sprite":"item_gem","tint":Color(1.0,0.55,0.15)},
	"ring_void":  {"kind":"ring","name":"Void Ring","status":1,"price":95,"sprite":"item_gem","tint":Color(0.55,0.35,0.85)},
	"ring_lore":  {"kind":"ring","name":"Ring of Lore","price":85,"sprite":"item_gem","tint":Color(0.50,1.00,0.60)},
	"ring_ward":  {"kind":"ring","name":"Ring of Warding","price":90,"sprite":"item_gem","tint":Color(0.90,0.90,1.00)},
}

# ---- Achievements ----
# Unlocked live during play; stored in meta.json under "achv" (array of ids).
# ---- Talents ----
# At levels 5, 10 and 15 the hero chooses one of three talents; at 20 the
# class's ultimate awakens on its own. Talents stack with perks.
const TALENT_TIERS := {
	5: ["t_brutal", "t_stonehide", "t_swift"],
	10: ["t_vampiric", "t_slayer", "t_avarice"],
	15: ["t_undying", "t_double_edge", "t_evasive"],
}
const TALENTS := {
	"t_brutal":     {"name":"Brutality",   "desc":"+15% critical chance, always."},
	"t_stonehide":  {"name":"Stonehide",   "desc":"+2 DEF at once, and +20 max HP."},
	"t_swift":      {"name":"Swift",       "desc":"Every ability recharges one turn faster."},
	"t_vampiric":   {"name":"Vampirism",   "desc":"Melee blows drink 20% of their damage back as HP."},
	"t_slayer":     {"name":"Slayer",      "desc":"+35% melee damage against elites and bosses."},
	"t_avarice":    {"name":"Honest Greed","desc":"+30% gold from every pile you pick up."},
	"t_undying":    {"name":"Undying Heart","desc":"Once per floor, a killing blow leaves you at 1 HP."},
	"t_double_edge":{"name":"Double Edge", "desc":"+35% damage you deal — and +35% damage you take."},
	"t_evasive":    {"name":"Evasion",     "desc":"One blow in five passes you by entirely."},
	# the level-20 ultimates, one per class, granted — not chosen
	"u_warlord":    {"name":"Warlord",     "desc":"+25% melee damage; Power Strike recharges 2 faster; Bulwark also Empowers."},
	"u_archon":     {"name":"Archon",      "desc":"+50% damage from your spells, and +20 max MP."},
	"u_ghost":      {"name":"Ghost",       "desc":"Vanish costs no turn, lasts 4 blows, and +10% critical chance."},
	"u_sanctified": {"name":"Sanctified",  "desc":"Mend and Hymn heal 50% more; Hymn recharges 3 faster."},
	"u_hawkeye":    {"name":"Hawkeye",     "desc":"+30% damage against Frozen or Stunned foes, and +1 vision."},
	"u_stillwater": {"name":"Still Water", "desc":"Still Water costs no turn and Shielded + Regen last twice as long."},
}
const ULTIMATES := {"warrior":"u_warlord", "mage":"u_archon", "rogue":"u_ghost",
	"cleric":"u_sanctified", "ranger":"u_hawkeye", "monk":"u_stillwater"}

const ACHIEVEMENTS := {
	"first_blood": {"name":"First Blood",  "desc":"Slay your first foe"},
	"delver":      {"name":"Delver",       "desc":"Reach depth 3"},
	"deep_delver": {"name":"Deep Delver",  "desc":"Reach depth 6"},
	"hoarder":     {"name":"Hoarder",      "desc":"Carry 100 gold at once"},
	"abyssal":     {"name":"Abyssal",      "desc":"Reach depth 10"},
	"warden_bane": {"name":"Warden's Bane","desc":"Slay 3 Prison Wardens"},
	"master":      {"name":"Master of the Deep","desc":"Reach level 20"},
	"gold_coffin": {"name":"Gold Coffin",  "desc":"Die carrying 200 gold or more"},
	"torchbearer": {"name":"Torchbearer",  "desc":"Light a torch"},
	"vaultbreaker":{"name":"Vaultbreaker", "desc":"Open a sealed vault"},
	"elite_slayer":{"name":"Elite Slayer", "desc":"Defeat an elite foe"},
	"boss_hunter": {"name":"Boss Hunter",  "desc":"Defeat a boss"},
	"veteran":     {"name":"Veteran",      "desc":"Reach level 5"},
	"survivor":    {"name":"Survivor",     "desc":"Escape the Hollow King's depths"},
	"relic_hunter": {"name":"Relic Hunter", "desc":"Claim a boss relic"},
	"fully_reliqued":{"name":"Grave Robber","desc":"Carry all five relics at once"},
	"storm_blessed":{"name":"Crimson Escape","desc":"Live to see 30% HP under a Blood Moon"},
	"company":     {"name":"Company",      "desc":"Hire a companion and descend together"},
	"charmed":     {"name":"Charmed",      "desc":"Accept a fairy's blessing"},
	"caravan":     {"name":"Caravan",      "desc":"Trade with a wandering merchant"},
	"bounty_master": {"name":"Bounty Master","desc":"Complete a bounty for the merchants"},
	"chest_buster": {"name":"Chest Buster",  "desc":"Survive a mimic's ambush"},
	"lore_scholar": {"name":"Lore Scholar",  "desc":"Read 5 lore tablets in one run"},
	"truth_seeker": {"name":"Truth Seeker",  "desc":"Read every tablet, then escape the depths"},
	"eternal_delve":{"name":"Eternal Delve", "desc":"Escape the depths again, in New Game Plus"},
	"insured":     {"name":"Insured",       "desc":"Win your stolen gold back from the guild"},
	"chain_master":{"name":"Chain Master",  "desc":"Complete three bounties in one run"},
	"exterminator":{"name":"Exterminator", "desc":"Slay twelve different kinds of foe in one run"},
}

# ---- Lore ----
# Fragments of the Hollow King's story, etched on tablets scattered in the depths.
# Read them with F; they fold into meta.json ("lore") and show in the bestiary.
const LORE := {
	"lore_crown": {"title":"The Hollow Crown", "text":"They say the King traded his crown for one answer. The dark answered, and he has been running ever since."},
	"lore_first": {"title":"The First Delvers", "text":"Seven explorers went down with torches and ropes. Six came back up. The seventh wrote this tablet and stayed."},
	"lore_torch": {"title":"On Torchlight", "text":"The dark below is not empty. It watches the light the way a cat watches a mouse."},
	"lore_echo": {"title":"The Echoes", "text":"The monsters were delvers once, the ones who went before. The depths do not kill you. They repurpose you."},
	"lore_vault": {"title":"The Sunken Vault", "text":"Gold means nothing underground, yet the King still counts his. You can hear him counting, some nights."},
	"lore_fairy": {"title":"Fairy-light", "text":"The fairy-lights are lanterns of the lost seventh delver. They still seek the way out. Do not lead them deeper."},
	"lore_mirror": {"title":"The Mirror Gallery", "text":"Every mirror below shows a you that stayed a little longer. None of them are glad to see you."},
	"lore_king": {"title":"The Hollow King", "text":"He was not always hollow. Read the tablets in order and you will find what was taken out of him."},
	"lore_stairs": {"title":"The Stairs", "text":"The stairs go deeper than any map admits. The King's vault is at the bottom, and the bottom is lined with old bones."},
	"lore_way_out": {"title":"The Way Out", "text":"There is one way out and it is the way you came in. The King knows this. That is the joke."},
	"lore_jailer": {"title":"The Iron Jailer", "text":"Before the King wore a crown, he wore chains. The Jailer kept them well-oiled, and the oil kept the rust from his conscience."},
	"lore_hollow": {"title":"What Remains", "text":"They asked the King what the dark wanted. He said: \"Nothing. That is the horror of it. We fill it ourselves, and call it a kingdom.\""},
}

# Item pools by tier for loot generation
const WEAPON_TIERS := {1:["wpn_dagger","wpn_staff"],2:["wpn_sword","wpn_saber"],3:["wpn_blade","wpn_axe","wpn_spear","wpn_crystalstaff"],4:["wpn_hammer","wpn_battleaxe","wpn_runeshard","wpn_glaive"],5:["wpn_goldsword","wpn_kingsblade","wpn_malice"]}
const ARMOR_TIERS := {1:["arm_shield"],2:["arm_buckler"],3:["arm_chain"],4:["arm_mithril"],5:["arm_plate"]}

# ---- Enemies ----
# hp/atk/def/xp are base; scaled by depth. speed = moves per turn chance.
const ENEMIES := {
	"rat":    {"name":"Giant Rat","sprite":"mon_rat","hp":8,"atk":3,"def":0,"xp":4,"min":1},
	"bat":    {"name":"Cave Bat","sprite":"mon_bat","hp":6,"atk":3,"def":0,"xp":4,"min":1},
	"slime":  {"name":"Green Slime","sprite":"mon_slime","hp":12,"atk":3,"def":1,"xp":5,"min":1},
	"spider": {"name":"Cave Spider","sprite":"mon_spider","hp":10,"atk":4,"def":1,"xp":6,"min":2,
		"onhit":{"id":"weak","t":3,"p":2}},
	"crab":   {"name":"Armored Crab","sprite":"mon_crab","hp":16,"atk":4,"def":3,"xp":8,"min":3},
	"skeleton":{"name":"Skeleton","sprite":"mon_ghost","tint":Color(0.88,0.88,0.78),"hp":15,"atk":5,"def":2,"xp":9,"min":3,"res":10},
	"ghost":  {"name":"Lost Ghost","sprite":"mon_ghost","hp":14,"atk":6,"def":1,"xp":10,"min":4,"res":15},
	"archer": {"name":"Bone Archer","sprite":"mon_orc","tint":Color(0.72,0.82,0.72),"hp":11,"atk":4,"def":1,"xp":11,"min":4,"ranged":true,"ranged_dmg":5,"range":7},
	"orc":    {"name":"Orc Brute","sprite":"mon_orc","hp":22,"atk":7,"def":3,"xp":14,"min":5},
	"imp":    {"name":"Fire Imp","sprite":"mon_bat","tint":Color(1.0,0.5,0.3),"hp":13,"atk":4,"def":1,"xp":13,"min":6,"ranged":true,"ranged_dmg":4,"range":6,"burn":true},
	"zombie": {"name":"Zombie","sprite":"mon_slime","tint":Color(0.6,0.75,0.55),"hp":28,"atk":6,"def":2,"xp":14,"min":7,"res":10},
	"wraith": {"name":"Wraith","sprite":"mon_ghost","tint":Color(0.72,0.5,0.92),"hp":18,"atk":9,"def":2,"xp":18,"min":9,"drain":true,"res":15},
	"golem":  {"name":"Stone Golem","sprite":"mon_crab","tint":Color(0.62,0.66,0.75),"hp":42,"atk":8,"def":6,"xp":22,"min":10,"res":20},
	"hound":  {"name":"Hellhound","sprite":"mon_rat","tint":Color(1.0,0.45,0.25),"hp":24,"atk":10,"def":2,"xp":20,"min":11,
		"onhit":{"id":"burn","t":3,"p":2}},
	"lich":   {"name":"Deep Lich","sprite":"mon_orc","tint":Color(0.55,0.45,0.95),"hp":30,"atk":8,"def":3,"xp":26,"min":12,"res":20,
		"ranged":true,"ranged_dmg":8,"range":8},
	"slime_king":{"name":"Slime King","sprite":"mon_slime","tint":Color(0.9,0.78,0.25),"hp":34,"atk":6,"def":3,"xp":30,"min":5,
		"onhit":{"id":"weak","t":2,"p":2}},
	"warden":  {"name":"Prison Warden","sprite":"mon_warden","hp":24,"atk":8,"def":4,"xp":16,"min":3},
	"sentinel":{"name":"Rusted Sentinel","sprite":"mon_crab","tint":Color(0.75,0.55,0.40),"hp":32,"atk":7,"def":5,"xp":17,"min":7,"res":15},
	"ogre":    {"name":"Ogre","sprite":"mon_ogre","hp":34,"atk":9,"def":3,"xp":22,"min":10},
	"delver":  {"name":"Hollow Delver","sprite":"mon_delver","hp":18,"atk":6,"def":2,"xp":15,"min":6},
	"shrieker":{"name":"Deep Shrieker","sprite":"mon_bat","tint":Color(0.75,0.45,0.95),"hp":16,"atk":5,"def":1,"xp":14,"min":8,
		"ranged":true,"ranged_dmg":6,"range":6},
	"spitter":{"name":"Bog Spitter","sprite":"mon_slime","tint":Color(0.45,0.8,0.35),"hp":20,"atk":6,"def":1,"xp":16,"min":6,
		"onhit":{"id":"poison","t":3,"p":2}},
	# the mimic never wanders the floors — it waits inside a chest (_open_chest)
	"mimic":  {"name":"Mimic","sprite":"mon_mimic","hp":22,"atk":8,"def":4,"xp":18,"min":2,"pool":false},
	"herald": {"name":"Void Herald","sprite":"mon_ghost","tint":Color(0.7,0.4,0.95),"hp":16,"atk":3,"def":2,"xp":14,"res":10,"min":4,"pool":false},
	"goblin": {"name":"Treasure Goblin","sprite":"mon_rat","tint":Color(1.0,0.85,0.3),"hp":7,"atk":2,"def":0,"xp":12,"min":2,"pool":false},
}

# Bosses (one per boss depth: 5, 10, 15...)
const BOSSES := {
	"slime_king":  {"name":"Slime King","sprite":"mon_slime","hp":60,"atk":8,"def":3,"xp":60,"scale":2.0,"tint":Color(0.6,1,0.6),
		"onhit":{"id":"weak","t":3,"p":2}},
	"orc_warlord": {"name":"Orc Warlord","sprite":"mon_orc","hp":90,"atk":12,"def":6,"xp":100,"scale":2.0,"tint":Color(1,0.7,0.6),
		"ranged":true,"ranged_dmg":8,"range":5},
	"ghost_lord":  {"name":"Ghost Lord","sprite":"mon_ghost","hp":120,"atk":16,"def":8,"xp":160,"scale":2.0,"tint":Color(0.8,0.85,1),
		"drain":true,"res":15},
	"iron_jailer": {"name":"The Iron Jailer","sprite":"mon_jailer","hp":150,"atk":18,"def":9,"xp":200,"scale":2.0,
		"onhit":{"id":"stun","t":1,"p":1}},
}

# Each entry is the next threshold at which a boss changes form. Crossing a
# threshold refills that form's HP and applies its one-time stat change. The
# final form must still be killed before loot or a win is awarded.
const BOSS_PHASES := {
	"slime_king": [
		{"at":0.66,"name":"Slime King: Crowned","atk_mult":1.25,"def_add":1},
		{"at":0.33,"name":"Slime King: Devourer","atk_mult":1.5,"def_add":2},
	],
	"orc_warlord": [
		{"at":0.65,"name":"Orc Warlord: Bloodied","atk_mult":1.2,"def_add":1},
		{"at":0.35,"name":"Orc Warlord: Rampaging","atk_mult":1.4,"def_add":2},
	],
	"ghost_lord": [
		{"at":0.66,"name":"Ghost Lord: Unbound","atk_mult":1.2,"def_add":1},
		{"at":0.33,"name":"Ghost Lord: Hollow","atk_mult":1.4,"def_add":1},
	],
	"iron_jailer": [
		{"at":0.70,"name":"The Iron Jailer: Unchained","atk_mult":1.15,"def_add":2},
		{"at":0.40,"name":"The Iron Jailer: Last Sentence","atk_mult":1.35,"def_add":2},
	],
}
const BOSS_DEPTH := 5

# Small vermin that break and run when badly hurt (never elites or bosses).
# Treasure goblins are fliers too, but they run at ANY wound level.
const FLEE_ALWAYS := ["goblin"]

# ---- Hirelings ----
# The first contract is always available. A second contract unlocks at this
# hero level; old saves simply have an empty second slot.
const HIRELING_SECOND_LEVEL := 6
# Mercenaries the merchant puts up for hire. They follow the hero, fight what
# fights them, gain XP and level up, and are lost for good if they fall.
const HIRELINGS := {
	"war_hound":  {"name":"War Hound","sprite":"mon_rat","tint":Color(0.55,0.7,0.95),
		"hp":22,"atk":5,"def":1,"price":60,"min":2,
		"quips":["(The hound growls low at the dark.)", "(The hound's tail wags — once.)", "(The hound barks twice, then waits.)"]},
	"sellsword":  {"name":"Sellsword","sprite":"player_warrior","tint":Color(0.75,0.78,0.85),
		"hp":28,"atk":6,"def":2,"price":110,"min":4,
		"quips":["\"Pay me when we're out, and I'll say it was fun.\"", "\"I've seen worse. Barely.\"", "\"Keep your gold. Watch your six.\""]},
	"apprentice": {"name":"Apprentice","sprite":"player_mage","tint":Color(0.5,0.85,1.0),
		"hp":16,"atk":4,"def":0,"price":90,"min":4,"ranged":true,"ranged_dmg":5,"range":5,
		"quips":["\"Is it permitted to levitate in here?\"", "\"I read about this in chapter four!\"", "\"Careful — that rune looked graded.\""]},
	"gravedigger": {"name":"Gravebound Veteran","sprite":"hire_veteran",
		"hp":34,"atk":7,"def":3,"price":130,"min":6,
		"quips":["\"I've been dead twice. Both times by ambush.\"", "\"Stay behind the wall of blades, kid.\"", "\"One more descent and I am too old for this.\""]},
	"charmer": {"name":"Hollow Charmer","sprite":"hire_charmer",
		"hp":20,"atk":5,"def":1,"price":100,"min":5,"ranged":true,"ranged_dmg":6,"range":6,
		"quips":["\"The dark hums in E-flat, you know.\"", "\"I only take jobs with singing at the end.\"", "\"Don't mind the shadows — they are shy.\""]},
}

# ---- Relics ----
# Passive trinkets dropped by bosses. They last the whole run and stack with
# everything else the hero carries.
const RELICS := {
	"vampiric_fang": {"name":"Vampiric Fang", "desc":"Heal 1 HP for every 3 damage you deal."},
	"coin_of_greed": {"name":"Coin of Greed", "desc":"Gold you find is worth 25% more."},
	"stone_heart": {"name":"Stone Heart", "desc":"+2 max HP per kill, up to +20."},
	"ember_idol": {"name":"Ember Idol", "desc":"Your strikes set foes alight for 2 turns."},
	"hollow_crown": {"name":"Hollow Crown", "desc":"Foes miss you 15% of the time."},
}
const RELIC_IDS: Array = ["vampiric_fang", "coin_of_greed", "stone_heart", "ember_idol", "hollow_crown"]

# ---- Floor modifiers ----
# A roll each floor twists that floor's rules. Empty string = a plain floor.
const FLOOR_MODS := {
	"blood_moon": {"name":"Blood Moon", "desc":"Foes are 30% mightier; gold is worth 50% more."},
	"dark_fall": {"name":"Dark Fall", "desc":"A creeping dark shrinks your sight by 2."},
	"midas_touched": {"name":"Midas Touch", "desc":"Gold on this floor is worth double."},
	"swarm": {"name":"Swarming Dark", "desc":"Half again as many foes, but frailer."},
	"dread_ground": {"name":"Dread Ground", "desc":"Every foe's death has a 20% chance to curse your gear."},
	"pack": {"name":"Hunter's Pack", "desc":"Foes with another foe beside them strike +1 harder."},
}
const FLOOR_MOD_IDS: Array = ["blood_moon", "dark_fall", "midas_touched", "swarm", "dread_ground", "pack"]

# ---- Floor events ----
# Things that can appear mid-floor: a blessing fairy or a wandering merchant.
const EVENT_KINDS := {
	"fairy": {"name": "Fairy", "desc": "A blessing, then gone with the light."},
	"merchant": {"name": "Wandering Merchant", "desc": "Trades for 25 turns, then rolls off."},
	"cache": {"name": "Sealed Cache", "desc": "Gold and supplies, then gone; waits 30 turns."},
	"rune": {"name": "Watch Rune", "desc": "Reveals the floor and grants a short blessing; waits 20 turns."},
}

# ---- Elite enemies ----
# A fraction of spawns roll as elites: tougher, brighter, richer drops.
const ELITE := {"chance":0.14, "hp":2.2, "atk":1.5, "xp":2.6,
	"tint":Color(1.0,0.85,0.35), "prefix":"Elite"}

# ---- Floor traps ----
# Hidden hazards; stepping on one deals damage and disarms it.
# "hidden" chance is the fraction that start invisible (rest are seen as marks).
const TRAP := {"dmg":6, "dmg_per_depth":0.8, "hidden":0.6}

# ---- Shrines ----
# Step on one to trigger a random effect; the shrine is then spent.
const SHRINES := [
	{"kind":"bless_heal",   "text":"warm light knit your wounds shut",
	 "epi":"Give, and it shall be given back tenfold."},
	{"kind":"bless_atk",    "text":"a surge of strength fills your arms",
	 "epi":"The Hollow King forged his crown from broken oaths."},
	{"kind":"bless_def",    "text":"spectral stone plates your skin",
	 "epi":"Stone remembers what flesh forgets."},
	{"kind":"bless_regen",  "text":"nature's vigor takes root in you",
	 "epi":"Even here, green things grow through the dark."},
	{"kind":"bless_mp",     "text":"arcane energy floods your mind",
	 "epi":"Thought is a candle; this is the wind that carries it."},
	{"kind":"bless_cleanse","text":"a holy light strips the shadows from your gear",
	 "epi":"What binds you was only ever held by your grip."},
	{"kind":"curse_gambit", "text":"the shrine drinks your blood for power",
	 "epi":"Pay the toll, little pilgrim."},
	{"kind":"shrine_gamble", "text":"a well of dark water glitters beneath the shrine",
	 "epi":"Fortune feeds on the bold."},
	{"kind":"curse_swarm",  "text":"the shrine screams — things answer!",
	 "epi":"Do not wake it. Do not wake it. Too late."},
]

# ---- Shop ----
# Merchants sell potions plus tier-appropriate gear (stock built in game.gd).
# ---- Sets ----
# Pieces carry a "set" id; wearing two pays bonus2, three pays bonus3.
# Pieces are rare: elites drop them, bosses drop them freely, shops never.
const SETS := {
	"jailer": {"name":"Iron Jailer's Garb", "bonus2":"+2 DEF",
	           "bonus3":"foes' blows land 1 point lighter"},
	"hollow": {"name":"Hollow Regalia", "bonus2":"+1 ATK",
	           "bonus3":"experience gained +25%"},
	"ember":  {"name":"Ember Court", "bonus2":"lava cannot harm you",
	           "bonus3":"critical chance +15%"},
}

# Normal deep-slot gear by tier, for floor loot and the merchants' shelves.
const SLOT_TIERS := {1:["itm_helm_cap","itm_glove_wraps","itm_pant_leather","itm_boot_soft"],
	2:["itm_amu_bone"],
	3:["itm_helm_iron","itm_glove_gaunt","itm_pant_chain","itm_boot_iron"],
	4:["itm_amu_jade"],
	5:["itm_helm_war","itm_glove_found","itm_pant_plate","itm_boot_way"]}

const SHOP_POTIONS := ["pot_red","pot_blue","pot_green","pot_clear","pot_berserk","pot_aegis"]

# ---- Perks ----
# Every level-up offers three random perks; the player picks one. Stacking is
# allowed (Vigor twice = +16 max HP). Passive perks are read where they apply.
const PERKS := {
	"vigor":   {"name":"Vigor",      "desc":"+8 max HP and heal 8"},
	"might":   {"name":"Might",      "desc":"+2 attack"},
	"guard":   {"name":"Guard",      "desc":"+1 defense"},
	"focus":   {"name":"Focus",      "desc":"+6 max MP and restore 6"},
	"swift":   {"name":"Foresight",  "desc":"+1 vision range"},
	"keen":    {"name":"Keen Edge",  "desc":"+8% critical chance"},
	"leech":   {"name":"Leech",      "desc":"Heal 2 HP per kill"},
	"thorns":  {"name":"Thorns",     "desc":"Reflect 2 damage when hit"},
	"scholar": {"name":"Scholar",    "desc":"+20% experience gained"},
	"tempo":   {"name":"Tempo",      "desc":"-1 turn on ability cooldowns (min 1)"},
	"amplify": {"name":"Amplify",    "desc":"Your second abilities hit harder and last longer"},
	"trapmaster": {"name":"Trapmaster","desc":"Hidden traps on the floor betray themselves to your eye"},
}

# ---- Difficulty ----
# Chosen on the class-select screen and stored in the save. foe_hp/foe_atk
# scale spawned enemies; xp_mult and gold_mult scale what the player earns.
const DIFFS := {
	"story":  {"name":"Storyteller", "desc":"Foes are weaker; richer purses",
	           "foe_hp":0.8, "foe_atk":0.8, "xp_mult":1.0, "gold_mult":1.25},
	"normal": {"name":"Adventurer",  "desc":"The intended descent",
	           "foe_hp":1.0, "foe_atk":1.0, "xp_mult":1.0,  "gold_mult":1.0},
	"nightmare": {"name":"Nightmare","desc":"Deadly foes; braver rewards",
	           "foe_hp":1.3, "foe_atk":1.25, "xp_mult":1.25, "gold_mult":1.0},
}

func enemy_pool(depth:int) -> Array:
	var out := []
	for id in ENEMIES:
		if ENEMIES[id]["min"] <= depth and bool(ENEMIES[id].get("pool", true)):
			out.append(id)
	return out

func boss_for(cycle:int) -> String:
	var keys := BOSSES.keys()
	return keys[(cycle-1) % keys.size()]

func biome_for(depth:int) -> Dictionary:
	return BIOMES[(depth-1) % BIOMES.size()]

func item_by_tier(max_tier:int) -> Dictionary:
	# return {weapon: id or "", armor: id or ""} weighted to max_tier
	var wpool := []
	var apool := []
	for t in WEAPON_TIERS:
		if t <= max_tier: wpool.append_array(WEAPON_TIERS[t])
	for t in ARMOR_TIERS:
		if t <= max_tier: apool.append_array(ARMOR_TIERS[t])
	return {"weapon": wpool.pick_random() if not wpool.is_empty() else "",
			"armor": apool.pick_random() if not apool.is_empty() else ""}