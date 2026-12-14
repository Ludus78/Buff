-- Buff: the buffs on the player, matched against Data.lua; each one shown as an icon, as a bar or not
-- at all, in the player's order; the viewers' settings, the commands. Display.lua and Options.lua show them.

local ADDON, ns = ...

ns.test = false
local db

local function say(text) print("|cff4fc3f7Buff|r " .. text) end
ns.say = say

function ns.Open(v)
	if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
	return v
end

-- ---------------------------------------------------------------- spells

-- Whichever spell API the client has.
local function spellName(id)
	if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
	if C_Spell and C_Spell.GetSpellInfo then
		local info = C_Spell.GetSpellInfo(id)
		return info and info.name
	end
	if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function spellIcon(id)
	if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
	if GetSpellTexture then return GetSpellTexture(id) end
end

local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

-- A buff's name in the game's language, from its first ID the client knows; its English one otherwise.
function ns.Name(e)
	if e.shown == nil then
		for _, id in ipairs(e.ids) do
			local n = ns.Open(spellName(id))
			if type(n) == "string" and n ~= "" then e.shown = n break end
		end
		e.shown = e.shown or e.name
	end
	return e.shown
end

function ns.Icon(e)
	if e.icon == nil then
		for _, id in ipairs(e.ids) do
			local t = ns.Open(spellIcon(id))
			if t then e.icon = t break end
		end
		e.icon = e.icon or (e.icons and e.icons[1]) or QUESTION
	end
	return e.icon
end

-- ---------------------------------------------------------------- the index

local byId, byName, byIcon, byKey = {}, {}, {}, {}
local words = {} -- { word, entry }: a part of a name that is enough

local function index(e)
	byKey[e.key] = e
	for _, id in ipairs(e.ids) do
		byId[id] = byId[id] or e
		local n = ns.Open(spellName(id))
		if type(n) == "string" and n ~= "" then byName[strlower(n)] = byName[strlower(n)] or e end
	end
	byName[strlower(e.name)] = byName[strlower(e.name)] or e
	for _, n in ipairs(e.names or {}) do byName[strlower(n)] = byName[strlower(n)] or e end
	for _, t in ipairs(e.icons or {}) do byIcon[t] = byIcon[t] or e end
	for _, w in ipairs(e.words or {}) do words[#words + 1] = { w, e } end
end

ns.byKey = byKey

-- A buff seen in game that Data.lua does not know: its own entry, in "Others", kept between sessions.
local function seenEntry(key, s)
	local e = { cat = "seen", key = key, name = s.name or "?", ids = s.id and { s.id } or {}, icon = s.icon, shown = s.name }
	ns.BUFFS[#ns.BUFFS + 1] = e
	index(e)
	return e
end

-- The entry an aura belongs to, or a new one in "Others".
local function match(id, name, icon)
	local e = (id and byId[id]) or (name and byName[strlower(name)]) or (icon and byIcon[icon])
	if e then return e end
	if name then
		local low = strlower(name)
		for _, w in ipairs(words) do
			if string.find(low, w[1], 1, true) then return w[2] end
		end
	end
	if not (id or name) then return nil end
	local key = id and ("id:" .. id) or ("name:" .. name)
	if byKey[key] then return byKey[key] end
	db.seen[key] = { name = name, icon = icon, id = id }
	return seenEntry(key, db.seen[key])
end

-- ---------------------------------------------------------------- choices

-- Like the game's Cooldown Manager: every buff is shown as an icon, as a bar, or not shown. Those of
-- Data.lua start as icons, those seen in game start not shown.
ns.MODES = { "icon", "bar", "none" }

function ns.Track(e)
	local t = db.track[e.key]
	if t then return t end
	return e.cat == "seen" and "none" or "icon"
end

function ns.Enabled(e) return ns.Track(e) ~= "none" end

local place = {}
local function placeOf(e)
	if not place[e] then
		for i, x in ipairs(ns.BUFFS) do place[x] = i end
	end
	return place[e] or 9999
end

-- Where a buff sits among those of its category and mode: the player's order, then Data.lua's.
local function rank(e)
	return db.order[e.key] or (1000 + placeOf(e))
end

function ns.Entries(cat, mode)
	local out = {}
	for _, e in ipairs(ns.BUFFS) do
		if e.cat == cat and (mode == nil or ns.Track(e) == mode) then out[#out + 1] = e end
	end
	if mode == "none" or mode == nil then
		if cat == "seen" then
			table.sort(out, function(a, b) return ns.Name(a) < ns.Name(b) end)
		else
			table.sort(out, function(a, b) return placeOf(a) < placeOf(b) end)
		end
	else
		table.sort(out, function(a, b) return rank(a) < rank(b) end)
	end
	return out
end

-- Put a buff in a mode, before another buff of that mode (or last), and number the whole row again.
function ns.Move(e, mode, before)
	if before == e then return end
	db.track[e.key] = mode
	if mode ~= "none" then
		local row = ns.Entries(e.cat, mode)
		local out = {}
		for _, x in ipairs(row) do
			if x ~= e then
				if x == before then out[#out + 1] = e end
				out[#out + 1] = x
			end
		end
		if not before or before.cat ~= e.cat or ns.Track(before) ~= mode then out[#out + 1] = e end
		for i, x in ipairs(out) do db.order[x.key] = i end
	end
	ns.Refresh()
end

function ns.SetEnabled(e, on) ns.Move(e, on and "icon" or "none") end

-- Every buff of a category (or a search's) in a mode at once.
function ns.MoveAll(list, mode)
	-- Each lands last in its new row: its rank from another mode means nothing there.
	for _, e in ipairs(list) do db.track[e.key], db.order[e.key] = mode, nil end
	ns.Refresh()
end

-- Buffs a player can be missing: group, food, flasks, XP. Each one can be left out of it.
ns.CAN_MISS = { group = true, food = true, flask = true, xp = true }

-- The player's class token and level, read when asked (the save is shared by every character).
local function classToken()
	if not UnitClass then return nil end
	local _, token = UnitClass("player")
	return token
end

local function level()
	return UnitLevel and ns.Open(UnitLevel("player")) or 0
end

-- Shown missing without being ticked (a new install): Data.lua's `alert`, for this class and level.
function ns.AlertsByDefault(e)
	local a = e.alert
	if not (a == true or (type(a) == "table" and a[classToken() or ""])) then return false end
	if e.minLevel and level() < e.minLevel then return false end
	-- The cap from the client; 60 (classic era's) when it does not say.
	local cap = GetMaxPlayerLevel and ns.Open(GetMaxPlayerLevel()) or 60
	if e.leveling and level() >= cap then return false end
	return true
end

-- Before 1.1.2 (`db.byClass` nil) every buff of CAN_MISS was shown missing once the option was on;
-- a save from then keeps that. Since, only the ones of the player's class and the consumables, plus
-- those ticked by hand (`db.missingOn`).
function ns.Alerts(e)
	if ns.CAN_MISS[e.cat] ~= true or db.notMissing[e.key] then return false end
	if not db.byClass then return true end
	return db.missingOn[e.key] == true or ns.AlertsByDefault(e)
end

function ns.SetAlerts(e, on)
	db.notMissing[e.key] = (not on) or nil
	db.missingOn[e.key] = on or nil
	ns.Refresh()
end

local catOrder = {}
for i, c in ipairs(ns.CATEGORIES) do catOrder[c.key] = i end

-- ---------------------------------------------------------------- the auras

local function auraAt(i)
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		return C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
	end
	if UnitBuff then
		local name, icon, count, _, duration, expires, _, _, _, id = UnitBuff("player", i)
		if name then return { name = name, icon = icon, applications = count, duration = duration, expirationTime = expires, spellId = id } end
	end
end

-- The shown buffs on the player: { entry, icon, duration, expires, count, index }, one per buff;
-- whether some aura could not be read (secret); and every slot (or key) on, shown or not, so a
-- Prayer of Fortitude not displayed still covers a missing Fortitude.
function ns.Active()
	local found, secret, has = {}, false, {}
	for i = 1, 40 do
		local a = auraAt(i)
		if not a then break end
		if issecretvalue and issecretvalue(a) then
			secret = true
		else
			local name, icon, id = ns.Open(a.name), ns.Open(a.icon), ns.Open(a.spellId)
			if (a.name ~= nil and name == nil) or (a.spellId ~= nil and id == nil) then
				secret = true
			else
				local e = match(id, type(name) == "string" and name or nil, icon)
				if e then has[e.slot or e.key] = true end
				if e and ns.Enabled(e) then
					local expires = ns.Open(a.expirationTime) or 0
					local old = found[e.key]
					-- Two ranks or two auras of one buff: the one that lasts longest (0 lasts forever).
					if not old or (old.expires ~= 0 and (expires == 0 or expires > old.expires)) then
						found[e.key] = {
							entry = e, icon = icon or ns.Icon(e), duration = ns.Open(a.duration) or 0,
							expires = expires, count = ns.Open(a.applications) or 0, index = i,
							instance = ns.Open(a.auraInstanceID),
						}
					end
				end
			end
		end
	end
	return found, secret, has
end

-- By category, then the player's order inside it.
function ns.Sort(list)
	table.sort(list, function(a, b)
		local ca, cb = catOrder[a.entry.cat] or 99, catOrder[b.entry.cat] or 99
		if ca ~= cb then return ca < cb end
		return rank(a.entry) < rank(b.entry)
	end)
	return list
end

-- What a viewer ("icon" or "bar") shows: its buffs on, then (its option) its buffs missing, greyed.
-- `found`, `secret` and `has`: ns.Active()'s, when the caller read the auras already.
function ns.Shown(mode, found, secret, has)
	if not found then found, secret, has = ns.Active() end
	if not has then
		has = {}
		for _, s in pairs(found) do has[s.entry.slot or s.entry.key] = true end
	end
	local list = {}
	for _, s in pairs(found) do
		if ns.Track(s.entry) == mode then list[#list + 1] = s end
	end
	ns.Sort(list)
	local opts = ns.ViewerOptions(mode)
	if opts.missing and not secret then
		-- One per slot: no buff of it on, the first that alerts stands for the others.
		local missing, slots = {}, {}
		for _, e in ipairs(ns.BUFFS) do
			local slot = e.slot or e.key
			if ns.Track(e) == mode and not has[slot] and not slots[slot] and ns.Alerts(e) then
				slots[slot] = true
				missing[#missing + 1] = { entry = e, icon = ns.Icon(e), missing = true, duration = 0, expires = 0, count = 0 }
			end
		end
		ns.Sort(missing)
		for _, m in ipairs(missing) do list[#list + 1] = m end
	end
	return list
end

-- Test and edit mode: the viewer's first buffs of every category, as if on, with made-up times; a
-- few stand-ins when it has none, so it can still be placed.
function ns.Sample(mode)
	local list, now = {}, GetTime and GetTime() or 0
	local function add(e, i)
		local d = 60 * i
		list[#list + 1] = { entry = e, icon = ns.Icon(e), duration = d, expires = now + d * 0.7, count = i % 3 == 0 and 3 or 0, fake = true }
	end
	for i, c in ipairs(ns.CATEGORIES) do
		local row = ns.Entries(c.key, mode)
		if row[1] then add(row[1], i) end
	end
	if #list == 0 then
		for i, c in ipairs(ns.CATEGORIES) do
			local e = ns.Entries(c.key)[1]
			if e and i <= 3 then add(e, i) end
		end
	end
	return list
end

-- A viewer's settings, like the Edit Mode's for the Cooldown Manager.
local DEFAULTS = {
	icon = { size = 56, spacing = 8, perRow = 10, vertical = false, alpha = 100, timer = true, missing = false },
	bar = { width = 220, height = 24, spacing = 3, alpha = 100, timer = true, name = true, icon = true, up = false, missing = false },
}
ns.DEFAULTS = DEFAULTS

function ns.ViewerOptions(mode)
	return db[mode == "bar" and "bars" or "icons"]
end

-- ---------------------------------------------------------------- refresh

function ns.Refresh()
	if ns.Display then ns.Display.Update() end
	if ns.Options then ns.Options.Refresh() end
end

-- Edit mode: the viewers show themselves (with stand-ins), framed, and are dragged.
function ns.Editing() return db.locked == false end

-- ---------------------------------------------------------------- words

local fr = GetLocale() == "frFR"
ns.fr = fr
ns.L = fr and {
	title = "Réglages des buffs",
	help = "/buff : réglages · /buff edit : mode édition · /buff test · /buff reset (positions)",
	locked = "mode édition fermé : les buffs ne bougent plus et laissent passer les clics.",
	unlocked = "mode édition : glisse les cadres pour les placer, /buff edit pour le fermer.",
	testOn = "mode test : des buffs factices dans chaque afficheur. /buff test pour l'arrêter.",
	testOff = "mode test arrêté.",
	reset = "positions remises au centre.",
	icons = "Buffs suivis",
	bars = "Barres suivies",
	none = "Non affichés",
	iconsTip = "En gros au milieu de l'écran, en icônes.",
	barsTip = "En barres qui se vident, avec le nom.",
	noneTip = "Glisse un buff vers le haut pour le suivre.",
	dropHere = "Glisse un buff ici",
	empty = "Aucun",
	showAll = "Tout suivre",
	hideAll = "Ne rien suivre",
	search = "Chercher un buff",
	results = "Résultats",
	display = "Affichage",
	editMode = "Mode édition",
	editOn = "Fermer l'édition",
	test = "Test",
	size = "Taille",
	spacing = "Espacement",
	perRow = "Par ligne",
	alpha = "Opacité",
	width = "Largeur",
	height = "Hauteur",
	orient = "Sens",
	horizontal = "Horizontal",
	vertical = "Vertical",
	grow = "Pousse",
	growDown = "Vers le bas",
	growUp = "Vers le haut",
	timer = "Minuteur",
	name = "Nom",
	icon = "Icône",
	missing = "Montrer les manquants",
	alerts = "Alerte si manquant",
	asIcon = "Suivre en icône",
	asBar = "Suivre en barre",
	asNone = "Ne pas afficher",
	missingTip = "Manquant",
	clickTip = "Clic droit : ne plus le montrer manquant",
	dragTip = "Glisser : déplacer · Clic droit : options",
	noneSeen = "Les buffs que tu reçois et que l'addon ne connaît pas arrivent ici.",
	welcome = "|cffffd200/buff|r ouvre sa fenêtre : choisis les buffs affichés en gros au milieu de l'écran. Ceux qui te manquent (les tiens à lancer, bouffe, flacon) y sont grisés.",
	silenced = "%s n'est plus montré manquant. Pour annuler : |cffffd200/buff|r, clic droit sur le buff, coche « %s ».",
}
	or {
		title = "Buff settings",
		help = "/buff: settings · /buff edit: edit mode · /buff test · /buff reset (positions)",
		locked = "edit mode closed: the buffs stay put and let clicks through.",
		unlocked = "edit mode: drag the frames to place them, /buff edit to close it.",
		testOn = "test mode: stand-in buffs in every viewer. /buff test to stop it.",
		testOff = "test mode off.",
		reset = "positions back in the middle.",
		icons = "Tracked buffs",
		bars = "Tracked bars",
		none = "Not displayed",
		iconsTip = "Big in the middle of the screen, as icons.",
		barsTip = "As draining bars, with their name.",
		noneTip = "Drag a buff up to track it.",
		dropHere = "Drag a buff here",
		empty = "None",
		showAll = "Track all",
		hideAll = "Track none",
		search = "Search a buff",
		results = "Results",
		display = "Display",
		editMode = "Edit mode",
		editOn = "Close edit mode",
		test = "Test",
		size = "Size",
		spacing = "Spacing",
		perRow = "Per row",
		alpha = "Opacity",
		width = "Width",
		height = "Height",
		orient = "Orientation",
		horizontal = "Horizontal",
		vertical = "Vertical",
		grow = "Grows",
		growDown = "Down",
		growUp = "Up",
		timer = "Timer",
		name = "Name",
		icon = "Icon",
		missing = "Show the missing ones",
		alerts = "Alert when missing",
		asIcon = "Track as icon",
		asBar = "Track as bar",
		asNone = "Do not display",
		missingTip = "Missing",
		clickTip = "Right-click: stop showing it as missing",
		dragTip = "Drag: move · Right-click: options",
		noneSeen = "The buffs you get that the addon does not know land here.",
		welcome = "|cffffd200/buff|r opens its window: choose which buffs show big in the middle of the screen. The ones you are missing (yours to cast, food, flask) show there greyed.",
		silenced = "%s is no longer shown as missing. To undo: |cffffd200/buff|r, right-click the buff, tick \"%s\".",
	}

function ns.CategoryName(c) return fr and c.fr or c.en end

-- ---------------------------------------------------------------- commands

local function setEditing(on)
	db.locked = not on
	say(on and ns.L.unlocked or ns.L.locked)
	ns.Refresh()
end
ns.SetEditing = setEditing

SLASH_CYCLOPBUFF1, SLASH_CYCLOPBUFF2 = "/buff", "/cbuff"
SlashCmdList.CYCLOPBUFF = function(msg)
	local cmd = strlower(strtrim(msg or ""))
	if cmd == "" or cmd == "options" or cmd == "show" then
		if ns.Options then ns.Options.Toggle() end
	elseif cmd == "edit" then
		setEditing(not ns.Editing())
	elseif cmd == "lock" then
		setEditing(false)
	elseif cmd == "unlock" then
		setEditing(true)
	elseif cmd == "test" then
		ns.test = not ns.test
		say(ns.test and ns.L.testOn or ns.L.testOff)
		ns.Refresh()
	elseif cmd == "reset" then
		db.pos, db.barPos = nil, nil
		if ns.Display then ns.Display.Place() end
		say(ns.L.reset)
	else
		say(ns.L.help)
	end
end

-- ---------------------------------------------------------------- saved variables

-- 1.0.0 kept `off` (Data.lua's buffs turned off), `on` (seen ones turned on), `size` and `missing`:
-- they become the modes and the icons' settings, nothing the player chose is lost.
-- A new install (`fresh`) shows the icons' missing ones, those of the player's class (`byClass`);
-- an older save keeps what it had.
function ns.Upgrade(saved, fresh)
	if fresh then
		saved.byClass = true
		saved.icons = { missing = true }
	end
	saved.missingOn = saved.missingOn or {}
	saved.track = saved.track or {}
	saved.order = saved.order or {}
	saved.seen = saved.seen or {}
	saved.notMissing = saved.notMissing or {}
	for key in pairs(saved.off or {}) do saved.track[key] = saved.track[key] or "none" end
	for key in pairs(saved.on or {}) do saved.track[key] = saved.track[key] or "icon" end
	saved.off, saved.on = nil, nil
	for _, mode in ipairs({ "icon", "bar" }) do
		local k = mode == "bar" and "bars" or "icons"
		saved[k] = saved[k] or {}
		for name, value in pairs(DEFAULTS[mode]) do
			if saved[k][name] == nil then saved[k][name] = value end
		end
	end
	if saved.size then saved.icons.size, saved.size = saved.size, nil end
	if saved.missing ~= nil then saved.icons.missing, saved.missing = saved.missing, nil end
	if saved.locked == nil then saved.locked = true end
	return saved
end

-- ---------------------------------------------------------------- events

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "UNIT_AURA", "PLAYER_ENTERING_WORLD" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, unit)
	if event == "PLAYER_LOGIN" then
		CyclopBuffDB = ns.Upgrade(CyclopBuffDB or {}, CyclopBuffDB == nil)
		db = CyclopBuffDB
		ns.db = db
		for _, e in ipairs(ns.BUFFS) do index(e) end
		for key, s in pairs(db.seen) do
			if not byKey[key] then seenEntry(key, s) end
		end
		if ns.Display then ns.Display.Build() end
		if ns.Options then ns.Options.Build() end
		ns.Refresh()
		-- The first login, then once per new version: what it is and how to open it.
		local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
		local version = getMeta and getMeta(ADDON, "Version") or "?"
		if db.welcomed ~= version then
			db.welcomed = version
			say(ns.L.welcome)
		end
	elseif not db then
		return
	elseif event == "UNIT_AURA" then
		-- Only the viewers: the window lists choices, not the auras on.
		if unit == "player" and ns.Display then ns.Display.Update() end
	else
		ns.Refresh()
	end
end)
