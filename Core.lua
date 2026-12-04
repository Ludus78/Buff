-- Buff: the buffs on the player, matched against Data.lua, the choices, the commands. Display.lua
-- shows the chosen ones big in the middle of the screen, Options.lua is the window to choose them.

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

-- The buffs of Data.lua are on until turned off; those seen in game are off until turned on.
function ns.Enabled(e)
	if e.cat == "seen" then return db.on[e.key] == true end
	return not db.off[e.key]
end

function ns.SetEnabled(e, on)
	if e.cat == "seen" then
		db.on[e.key] = on or nil
	else
		db.off[e.key] = (not on) or nil
	end
	ns.Refresh()
end

function ns.Entries(cat)
	local out = {}
	for _, e in ipairs(ns.BUFFS) do
		if e.cat == cat then out[#out + 1] = e end
	end
	if cat == "seen" then table.sort(out, function(a, b) return ns.Name(a) < ns.Name(b) end) end
	return out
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

-- The chosen buffs on the player: { entry, icon, duration, expires, count, index }, one per buff, in
-- the categories' order; and whether some aura could not be read (secret).
function ns.Active()
	local found, secret = {}, false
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
	local list = {}
	for _, v in pairs(found) do list[#list + 1] = v end
	return list, secret, found
end

-- In the categories' order, then Data.lua's.
local place = {}
function ns.Sort(list)
	if not next(place) then
		for i, e in ipairs(ns.BUFFS) do place[e] = i end
	end
	table.sort(list, function(a, b)
		local ca, cb = catOrder[a.entry.cat] or 99, catOrder[b.entry.cat] or 99
		if ca ~= cb then return ca < cb end
		return (place[a.entry] or 9999) < (place[b.entry] or 9999)
	end)
	return list
end

-- What to show: the chosen buffs on, then (option) the chosen buffs missing, greyed. Only those a
-- player can have: the missing ones are only the known categories' group, food and flasks.
local MISSING = { group = true, food = true, flask = true, xp = true }

function ns.Shown()
	local list, secret, found = ns.Active()
	ns.Sort(list)
	if db.missing and not secret then
		local missing = {}
		for _, e in ipairs(ns.BUFFS) do
			if MISSING[e.cat] and ns.Enabled(e) and not found[e.key] and not db.notMissing[e.key] then
				missing[#missing + 1] = { entry = e, icon = ns.Icon(e), missing = true, duration = 0, expires = 0, count = 0 }
			end
		end
		ns.Sort(missing)
		for _, m in ipairs(missing) do list[#list + 1] = m end
	end
	return list
end

-- Test mode: the first chosen buff of every category, as if on, with made-up times.
function ns.Sample()
	local list, now = {}, GetTime and GetTime() or 0
	for i, c in ipairs(ns.CATEGORIES) do
		for _, e in ipairs(ns.Entries(c.key)) do
			if ns.Enabled(e) then
				local d = 60 * i
				list[#list + 1] = { entry = e, icon = ns.Icon(e), duration = d, expires = now + d * 0.7, count = i % 3 == 0 and 3 or 0, fake = true }
				break
			end
		end
	end
	return list
end

-- ---------------------------------------------------------------- refresh

function ns.Refresh()
	if ns.Display then ns.Display.Update() end
	if ns.Options then ns.Options.Refresh() end
end

-- ---------------------------------------------------------------- words

local fr = GetLocale() == "frFR"
ns.fr = fr
ns.L = fr and {
	title = "Buff",
	help = "/buff : options · /buff lock · /buff test · /buff reset (position)",
	locked = "verrouillé : les buffs ne bougent plus et laissent passer les clics.",
	unlocked = "déverrouillé : glisse le cadre pour le déplacer, /buff lock pour le figer.",
	testOn = "mode test : un buff de chaque catégorie. /buff test pour l'arrêter.",
	testOff = "mode test arrêté.",
	reset = "position remise au centre.",
	lock = "Verrouiller",
	missing = "Montrer les manquants (groupe, bouffe, flacons, XP), grisés",
	size = "Taille : %d",
	all = "Tout",
	none = "Rien",
	search = "Chercher",
	test = "Test",
	drag = "Buff : glisse pour déplacer",
	count = "%d / %d choisis",
	noneSeen = "Les buffs que tu reçois et que l'addon ne connaît pas arrivent ici.",
	missingTip = "Manquant",
	clickTip = "Clic droit : ne plus le montrer manquant",
}
	or {
		title = "Buff",
		help = "/buff: options · /buff lock · /buff test · /buff reset (position)",
		locked = "locked: the buffs stay put and let clicks through.",
		unlocked = "unlocked: drag the frame to move it, /buff lock to fix it.",
		testOn = "test mode: one buff of every category. /buff test to stop it.",
		testOff = "test mode off.",
		reset = "position back in the middle.",
		lock = "Lock",
		missing = "Show the missing ones (group, food, flasks, XP), greyed",
		size = "Size: %d",
		all = "All",
		none = "None",
		search = "Search",
		test = "Test",
		drag = "Buff: drag to move",
		count = "%d / %d chosen",
		noneSeen = "The buffs you get that the addon does not know land here.",
		missingTip = "Missing",
		clickTip = "Right-click: stop showing it as missing",
	}

function ns.CategoryName(c) return fr and c.fr or c.en end

-- ---------------------------------------------------------------- commands

SLASH_CYCLOPBUFF1, SLASH_CYCLOPBUFF2 = "/buff", "/cbuff"
SlashCmdList.CYCLOPBUFF = function(msg)
	local cmd = strlower(strtrim(msg or ""))
	if cmd == "" or cmd == "options" or cmd == "show" then
		if ns.Options then ns.Options.Toggle() end
	elseif cmd == "lock" or cmd == "unlock" then
		if cmd == "lock" then db.locked = true elseif cmd == "unlock" then db.locked = false end
		say(db.locked and ns.L.locked or ns.L.unlocked)
		ns.Refresh()
	elseif cmd == "test" then
		ns.test = not ns.test
		say(ns.test and ns.L.testOn or ns.L.testOff)
		ns.Refresh()
	elseif cmd == "reset" then
		db.pos = nil
		if ns.Display then ns.Display.Place() end
		say(ns.L.reset)
	else
		say(ns.L.help)
	end
end

-- ---------------------------------------------------------------- events

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "UNIT_AURA", "PLAYER_ENTERING_WORLD" }) do
	pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, unit)
	if event == "PLAYER_LOGIN" then
		CyclopBuffDB = CyclopBuffDB or {}
		db = CyclopBuffDB
		db.off = db.off or {}
		db.on = db.on or {}
		db.seen = db.seen or {}
		db.notMissing = db.notMissing or {}
		db.size = db.size or 56
		if db.locked == nil then db.locked = true end
		ns.db = db
		for _, e in ipairs(ns.BUFFS) do index(e) end
		for key, s in pairs(db.seen) do
			if not byKey[key] then seenEntry(key, s) end
		end
		if ns.Display then ns.Display.Build() end
		if ns.Options then ns.Options.Build() end
		ns.Refresh()
	elseif not db then
		return
	elseif event == "UNIT_AURA" then
		if unit == "player" then ns.Refresh() end
	else
		ns.Refresh()
	end
end)
