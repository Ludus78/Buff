-- Buff: every buff the addon knows, by category. A buff is found by its spell IDs (every rank), and by
-- its name in the game's language, read from its first ID at login; `names` and `icons` add other ways
-- for those Forever renames or redraws. Any other buff seen on the player lands in "Others", kept.

local ADDON, ns = ...

-- Shown in this order, in the window and in the middle of the screen.
ns.CATEGORIES = {
	{ key = "self", fr = "Buffs perso", en = "Self buffs" },
	{ key = "cd", fr = "Cooldowns", en = "Cooldowns" },
	{ key = "group", fr = "Buffs de groupe", en = "Group buffs" },
	{ key = "food", fr = "Bouffe", en = "Food" },
	{ key = "flask", fr = "Flacons et élixirs", en = "Flasks and elixirs" },
	{ key = "potion", fr = "Potions", en = "Potions" },
	{ key = "scroll", fr = "Parchemins", en = "Scrolls" },
	{ key = "world", fr = "Buffs de monde", en = "World buffs" },
	{ key = "xp", fr = "XP et camp", en = "XP and camp" },
	{ key = "seen", fr = "Autres (vus en jeu)", en = "Others (seen in game)" },
}

-- A buff can be "missing" (Core.lua's CAN_MISS categories). Its fields for that:
--   slot      buffs that stand for one another: any one on, none of them is missing, and only the
--             first is shown missing (Fortitude or its Prayer; any food; any flask).
--   alert     shown missing on a new install (1.1.2+) without being ticked: `true` for everyone (a
--             consumable), or the classes that cast it. The rest are only shown missing when ticked,
--             so nobody sees greyed buffs that no class of theirs gives.
--   minLevel  a flask needs level 50 to drink (its item's "Requires Level 50").
--   leveling  only while the player can still gain XP (below the level cap).
-- Not by default: talents (Divine Spirit, Kings, Trueshot), situational buffs (Shadow Protection,
-- Thorns, Dampen/Amplify), totems and the imp's Blood Pact (dropped or lost without the player's say),
-- and a paladin's blessings (one per target, so any default would be wrong for half the group).

local B = {}
local function add(cat, key, name, ids, extra)
	local e = extra or {}
	e.cat, e.key, e.name, e.ids = cat, key, name, ids
	B[#B + 1] = e
end

-- ---------------------------------------------------------------- self buffs
add("self", "inner_fire", "Inner Fire", { 588, 7128, 602, 1006, 10951, 10952 })
add("self", "pw_shield", "Power Word: Shield", { 17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901 })
add("self", "fear_ward", "Fear Ward", { 6346 })
add("self", "frost_armor", "Frost Armor", { 168, 7300, 7301 })
add("self", "ice_armor", "Ice Armor", { 7302, 7320, 10219, 10220 })
add("self", "mage_armor", "Mage Armor", { 6117, 22782, 22783 })
add("self", "mana_shield", "Mana Shield", { 1463, 8494, 8495, 10191, 10192, 10193 })
add("self", "ice_barrier", "Ice Barrier", { 11426, 13031, 13032, 13033 })
add("self", "demon_skin", "Demon Skin", { 687, 696 })
add("self", "demon_armor", "Demon Armor", { 706, 1086, 11733, 11734, 11735 })
add("self", "lightning_shield", "Lightning Shield", { 324, 325, 905, 945, 8134, 10431, 10432 })
add("self", "righteous_fury", "Righteous Fury", { 25780 })
add("self", "aspect_hawk", "Aspect of the Hawk", { 13165, 14318, 14319, 14320, 14321, 14322, 25296 })
add("self", "aspect_monkey", "Aspect of the Monkey", { 13163 })
add("self", "aspect_cheetah", "Aspect of the Cheetah", { 5118 })
add("self", "aspect_pack", "Aspect of the Pack", { 13159 })
add("self", "aspect_wild", "Aspect of the Wild", { 20043, 20190 })
add("self", "slice_dice", "Slice and Dice", { 5171, 6774 })
add("self", "stealth", "Stealth", { 1784, 1785, 1786, 1787 })
add("self", "unending_breath", "Unending Breath", { 5697 })

-- ---------------------------------------------------------------- cooldowns
add("cd", "recklessness", "Recklessness", { 1719 })
add("cd", "death_wish", "Death Wish", { 12328 })
add("cd", "berserker_rage", "Berserker Rage", { 18499 })
add("cd", "shield_wall", "Shield Wall", { 871 })
add("cd", "blade_flurry", "Blade Flurry", { 13877 })
add("cd", "adrenaline_rush", "Adrenaline Rush", { 13750 })
add("cd", "evasion", "Evasion", { 5277 })
add("cd", "sprint", "Sprint", { 2983, 8696, 11305 })
add("cd", "arcane_power", "Arcane Power", { 12042 })
add("cd", "combustion", "Combustion", { 11129 })
add("cd", "presence_of_mind", "Presence of Mind", { 12043 })
add("cd", "rapid_fire", "Rapid Fire", { 3045 })
add("cd", "innervate", "Innervate", { 29166 })
add("cd", "power_infusion", "Power Infusion", { 10060 })

-- ---------------------------------------------------------------- group buffs
add("group", "fortitude", "Power Word: Fortitude", { 1243, 1244, 1245, 2791, 10937, 10938 }, { slot = "stamina", alert = { PRIEST = true } })
add("group", "prayer_fortitude", "Prayer of Fortitude", { 21562, 21564 }, { slot = "stamina" })
add("group", "divine_spirit", "Divine Spirit", { 14752, 14818, 14819, 27841 }, { slot = "spirit" })
add("group", "prayer_spirit", "Prayer of Spirit", { 27681 }, { slot = "spirit" })
add("group", "shadow_protection", "Shadow Protection", { 976, 10957, 10958, 27683 })
add("group", "arcane_intellect", "Arcane Intellect", { 1459, 1460, 1461, 10156, 10157 }, { slot = "intellect", alert = { MAGE = true } })
add("group", "arcane_brilliance", "Arcane Brilliance", { 23028 }, { slot = "intellect" })
add("group", "dampen_magic", "Dampen Magic", { 604, 8450, 8451, 10173, 10174 })
add("group", "amplify_magic", "Amplify Magic", { 1008, 8455, 10169, 10170 })
add("group", "mark_wild", "Mark of the Wild", { 1126, 5232, 6756, 5234, 8907, 9884, 9885 }, { slot = "wild", alert = { DRUID = true } })
add("group", "gift_wild", "Gift of the Wild", { 21849, 21850 }, { slot = "wild" })
add("group", "thorns", "Thorns", { 467, 782, 1075, 8914, 9756, 9910 })
add("group", "might", "Blessing of Might", { 19740, 19834, 19835, 19836, 19837, 19838, 25291, 25782, 25916 })
add("group", "wisdom", "Blessing of Wisdom", { 19742, 19850, 19852, 19853, 19854, 25290, 25894, 25918 })
add("group", "kings", "Blessing of Kings", { 20217, 25898 })
add("group", "salvation", "Blessing of Salvation", { 1038, 25895 })
add("group", "light", "Blessing of Light", { 19977, 19978, 19979, 25890 })
add("group", "sanctuary", "Blessing of Sanctuary", { 20911, 20912, 20913, 20914, 25899 })
add("group", "devotion_aura", "Devotion Aura", { 465, 10290, 643, 10291, 1032, 10292, 10293 }, { slot = "paladin_aura", alert = { PALADIN = true } })
add("group", "retribution_aura", "Retribution Aura", { 7294, 10298, 10299, 10300, 10301 }, { slot = "paladin_aura" })
add("group", "concentration_aura", "Concentration Aura", { 19746 }, { slot = "paladin_aura" })
add("group", "battle_shout", "Battle Shout", { 6673, 5242, 6192, 11549, 11550, 11551, 25289 }, { alert = { WARRIOR = true } })
add("group", "trueshot_aura", "Trueshot Aura", { 19506, 20905, 20906 })
add("group", "strength_earth", "Strength of Earth", { 8076, 8162, 8163, 10441, 25362 })
add("group", "grace_air", "Grace of Air", { 8836, 10626, 25360 })
add("group", "mana_spring", "Mana Spring", { 5677, 10491, 10493, 10494 })
add("group", "blood_pact", "Blood Pact", { 6307, 7804, 7805, 11766, 11767 })

-- ---------------------------------------------------------------- food
-- Well Fed by its name in each language and by the Forever XP food's icon, as OutlawRoad finds it.
add("food", "well_fed", "Well Fed", { 19705, 19706, 19708, 19709, 19710, 19711, 24799, 25661 }, {
	slot = "food", alert = true,
	names = { "well fed", "bien nourri", "wohlgenährt", "bien alimentado", "сытость" },
	icons = { 133943, 136000 },
})
add("food", "squid", "Grilled Squid", { 18192 }, { slot = "food" })
add("food", "nightfin", "Nightfin Soup", { 18194 }, { slot = "food" })
add("food", "tuber", "Runn Tum Tuber Surprise", { 22730 }, { slot = "food" })
add("food", "sunfruit", "Blessed Sunfruit", { 18125 }, { slot = "food" })

-- ---------------------------------------------------------------- flasks and elixirs
add("flask", "flask_titans", "Flask of the Titans", { 17626 }, { slot = "flask", alert = { WARRIOR = true, ROGUE = true, HUNTER = true }, minLevel = 50 })
add("flask", "flask_power", "Flask of Supreme Power", { 17628 }, { slot = "flask", alert = { MAGE = true, WARLOCK = true }, minLevel = 50 })
add("flask", "flask_wisdom", "Flask of Distilled Wisdom", { 17627 }, { slot = "flask", alert = { PRIEST = true, DRUID = true, PALADIN = true, SHAMAN = true }, minLevel = 50 })
add("flask", "flask_chromatic", "Flask of Chromatic Resistance", { 17629 }, { slot = "flask" })
add("flask", "mongoose", "Elixir of the Mongoose", { 17538 })
add("flask", "giants", "Elixir of Giants", { 11405 })
add("flask", "brute_force", "Elixir of Brute Force", { 17537 })
add("flask", "greater_agility", "Elixir of Greater Agility", { 11334 })
add("flask", "agility", "Elixir of Agility", { 11328 })
add("flask", "lesser_agility", "Elixir of Lesser Agility", { 3160 })
add("flask", "ogre", "Elixir of Ogre's Strength", { 3164 })
add("flask", "greater_arcane", "Greater Arcane Elixir", { 17539 })
add("flask", "sages", "Elixir of the Sages", { 17535 })
add("flask", "greater_intellect", "Elixir of Greater Intellect", { 11396 })
add("flask", "wisdom_elixir", "Elixir of Wisdom", { 3166 })
add("flask", "shadow_power", "Elixir of Shadow Power", { 11474 })
add("flask", "firepower", "Elixir of Firepower", { 7844, 26276 })
add("flask", "frost_power", "Elixir of Frost Power", { 21920 })
add("flask", "fortitude_elixir", "Elixir of Fortitude", { 3593, 2378 })
add("flask", "superior_defense", "Elixir of Superior Defense", { 11348, 3220 })
add("flask", "trolls_blood", "Major Troll's Blood Potion", { 24361 })
add("flask", "gift_arthas", "Gift of Arthas", { 11371 })
add("flask", "firewater", "Winterfall Firewater", { 17038 })
add("flask", "juju_power", "Juju Power", { 16323 })
add("flask", "juju_might", "Juju Might", { 16329 })
add("flask", "roids", "R.O.I.D.S.", { 10667 })
add("flask", "scorpok", "Ground Scorpok Assay", { 10669 })
add("flask", "cortex", "Cerebral Cortex Compound", { 10692 })
add("flask", "lung_juice", "Lung Juice Cocktail", { 10668 })
add("flask", "gizzard", "Gizzard Gum", { 10693 })
add("flask", "water_breathing", "Elixir of Water Breathing", { 7178 })

-- ---------------------------------------------------------------- potions
add("potion", "mighty_rage", "Mighty Rage Potion", { 17528 })
add("potion", "free_action", "Free Action Potion", { 6615 })
add("potion", "living_action", "Living Action Potion", { 24364 })
add("potion", "restorative", "Restorative Potion", { 11359 })
add("potion", "swiftness", "Swiftness Potion", { 2379 })
add("potion", "invulnerability", "Limited Invulnerability Potion", { 3169 })
add("potion", "invisibility", "Invisibility Potion", { 11392, 3680 })
add("potion", "magic_resistance", "Magic Resistance Potion", { 11364 })
add("potion", "fire_protection", "Fire Protection Potion", { 17543, 7233 })
add("potion", "frost_protection", "Frost Protection Potion", { 17544, 7239 })
add("potion", "nature_protection", "Nature Protection Potion", { 17546, 7254 })
add("potion", "shadow_protection_potion", "Shadow Protection Potion", { 17548, 7242 })
add("potion", "arcane_protection", "Arcane Protection Potion", { 17549 })
add("potion", "holy_protection", "Holy Protection Potion", { 17545, 7245 })

-- ---------------------------------------------------------------- scrolls
add("scroll", "scroll_agility", "Scroll of Agility", { 8115, 8116, 8117, 12174 })
add("scroll", "scroll_strength", "Scroll of Strength", { 8118, 8119, 8120, 12179 })
add("scroll", "scroll_intellect", "Scroll of Intellect", { 8096, 8097, 8098, 12176 })
add("scroll", "scroll_stamina", "Scroll of Stamina", { 8099, 8100, 8101, 12178 })
add("scroll", "scroll_spirit", "Scroll of Spirit", { 8112, 8113, 8114, 12177 })
add("scroll", "scroll_protection", "Scroll of Protection", { 8091, 8094, 8095, 12175 })

-- ---------------------------------------------------------------- world buffs
add("world", "dragonslayer", "Rallying Cry of the Dragonslayer", { 22888 })
add("world", "zandalar", "Spirit of Zandalar", { 24425 })
add("world", "warchief", "Warchief's Blessing", { 16609 })
add("world", "songflower", "Songflower Serenade", { 15366 })
add("world", "fengus", "Fengus' Ferocity", { 22817 })
add("world", "moldar", "Mol'dar's Moxie", { 22818 })
add("world", "slipkik", "Slip'kik's Savvy", { 22820 })
add("world", "dmf", "Sayge's Dark Fortune", { 23768, 23736, 23766, 23738, 23737, 23735, 23767, 23769 })

-- ---------------------------------------------------------------- XP and camp (Forever)
add("xp", "well_rested", "Well-Rested", { 429959, 429960, 430947 }, {
	alert = true, leveling = true,
	names = { "well-rested", "well rested", "bien reposé" },
	words = { "sleeping bag", "couchage", "schlafsack", "saco de dormir", "bolsa de dormir" },
})

ns.BUFFS = B
