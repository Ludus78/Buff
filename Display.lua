-- Buff: the two viewers, like the Cooldown Manager's. "Tracked buffs": big icons in the middle of the
-- screen, time left under each, stacks, a border coloured by category. "Tracked bars": a bar per buff
-- that drains, with its icon, name and time. The missing ones greyed (an option of each viewer).
-- Outside edit mode they let clicks through; in edit mode they are framed, filled with stand-ins if
-- empty, and dragged anywhere, each place kept.

local ADDON, ns = ...

-- A colour per category, so a glance says which kind of buff it is.
local COLORS = {
	self = { 0.3, 0.9, 0.3 }, cd = { 1, 0.3, 0.9 }, group = { 0.3, 0.6, 1 }, food = { 1, 0.6, 0.2 },
	flask = { 0.7, 0.4, 1 }, potion = { 1, 0.25, 0.25 }, scroll = { 0.85, 0.75, 0.55 },
	world = { 1, 0.82, 0 }, xp = { 0.4, 1, 0.9 }, seen = { 0.7, 0.7, 0.7 },
}
ns.COLORS = COLORS
local EDIT = { 0.25, 0.65, 1 } -- the Edit Mode's blue

local viewers = {}
local throttle = 0

ns.Display = {}

local function db() return ns.db end

-- 1h, 12m, 3:05, 42: the time left, as short as it gets.
function ns.Display.Format(left)
	if left >= 3600 then return string.format("%dh", math.floor(left / 3600 + 0.5)) end
	if left >= 600 then return string.format("%dm", math.floor(left / 60 + 0.5)) end
	if left >= 60 then return string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)) end
	return string.format("%d", math.floor(left + 0.5))
end

local function font(fs, size)
	local path = fs:GetFont()
	if path then fs:SetFont(path, size, "OUTLINE") end
end

local function timeColor(fs, left)
	if left < 10 then fs:SetTextColor(1, 0.25, 0.25) elseif left < 60 then fs:SetTextColor(1, 0.82, 0) else fs:SetTextColor(1, 1, 1) end
end

local function tooltip(self)
	local s = self.data
	if not s then return end
	GameTooltip:SetOwner(self, "ANCHOR_TOP")
	local done = false
	if not s.missing and not s.fake then
		if s.instance and GameTooltip.SetUnitBuffByAuraInstanceID then
			done = pcall(GameTooltip.SetUnitBuffByAuraInstanceID, GameTooltip, "player", s.instance, "HELPFUL")
		elseif s.index and GameTooltip.SetUnitBuff then
			done = pcall(GameTooltip.SetUnitBuff, GameTooltip, "player", s.index)
		end
	end
	if not done then GameTooltip:AddLine(ns.Name(s.entry), 1, 0.82, 0) end
	if s.missing then
		GameTooltip:AddLine(ns.L.missingTip, 1, 0.3, 0.3)
		GameTooltip:AddLine(ns.L.clickTip, 0.7, 0.7, 0.7)
	end
	GameTooltip:Show()
end

-- ---------------------------------------------------------------- a viewer

local Viewer = {}
Viewer.__index = Viewer

-- Kept by its centre: the client re-anchors a dragged frame on a corner, and the icons' width changes
-- with their number, so a corner would slide the row sideways.
function Viewer:SavePlace()
	local f = self.frame
	local cx, cy = f:GetCenter()
	local ux, uy = UIParent:GetCenter()
	if cx and ux then
		db()[self.posKey] = { "CENTER", "CENTER", cx - ux, cy - uy }
		self:Place()
	else
		local point, _, rel, x, y = f:GetPoint()
		db()[self.posKey] = { point, rel, x, y }
	end
end

function Viewer:Place()
	local f = self.frame
	f:ClearAllPoints()
	local p = db()[self.posKey]
	if p then f:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else f:SetPoint("CENTER", UIParent, "CENTER", self.home[1], self.home[2]) end
end

function Viewer:Hook(w)
	w:RegisterForDrag("LeftButton")
	w:SetScript("OnDragStart", function() if ns.Editing() then self.frame:StartMoving() end end)
	w:SetScript("OnDragStop", function()
		self.frame:StopMovingOrSizing()
		self:SavePlace()
	end)
	w:SetScript("OnEnter", tooltip)
	w:SetScript("OnLeave", function() GameTooltip:Hide() end)
	w:SetScript("OnMouseUp", function(item, button)
		if button == "RightButton" and item.data and item.data.missing then
			local e = item.data.entry
			ns.SetAlerts(e, false)
			-- Its icon is gone, so the way back is said, and /buff opens on its category.
			ns.say(string.format(ns.L.silenced, ns.Name(e), ns.L.alerts))
			if ns.Options and ns.Options.Focus then ns.Options.Focus(e.cat) end
		end
	end)
end

local function newViewer(mode, name, posKey, home, label)
	local v = setmetatable({ mode = mode, posKey = posKey, home = home, items = {}, shown = {} }, Viewer)
	local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:SetFrameStrata("MEDIUM")
	f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
	v.frame = f
	v:Hook(f)
	f:SetScript("OnEnter", nil)
	v.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	v.label:SetPoint("BOTTOM", f, "TOP", 0, 6)
	v.label:SetText(label)
	v.label:SetTextColor(EDIT[1], EDIT[2], EDIT[3])
	v:Place()
	f:Hide()
	viewers[mode] = v
	return v
end

-- ---------------------------------------------------------------- icons

local function newIcon(v, i)
	local b = CreateFrame("Frame", nil, v.frame, "BackdropTemplate")
	b:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 2 })
	b.tex = b:CreateTexture(nil, "ARTWORK")
	b.tex:SetPoint("TOPLEFT", 2, -2)
	b.tex:SetPoint("BOTTOMRIGHT", -2, 2)
	b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local ok, cd = pcall(CreateFrame, "Cooldown", nil, b, "CooldownFrameTemplate")
	if ok and cd then
		cd:SetAllPoints(b.tex)
		if cd.SetReverse then cd:SetReverse(true) end
		if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(true) end
		if cd.SetDrawEdge then cd:SetDrawEdge(false) end
		b.cd = cd
	end
	-- The texts on a frame above the cooldown's sweep, which would darken them.
	b.over = CreateFrame("Frame", nil, b)
	b.over:SetAllPoints()
	b.over:SetFrameLevel((b:GetFrameLevel() or 0) + 3)
	b.time = b.over:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	b.time:SetPoint("TOP", b, "BOTTOM", 0, -2)
	b.count = b.over:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
	b.count:SetPoint("BOTTOMRIGHT", -3, 3)
	v:Hook(b)
	v.items[i] = b
	return b
end

local function iconTime(b, now, o)
	local s = b.data
	if s.missing or s.expires == 0 or s.duration == 0 then
		b.time:SetText("")
		return
	end
	if s.fake and s.expires <= now then s.expires = now + s.duration end -- stand-ins start again
	local left = math.max(0, s.expires - now)
	local c = COLORS[s.entry.cat] or COLORS.seen
	if left > 0 and left < 10 then
		b:SetBackdropBorderColor(1, 0.25, 0.25, 1)
		if not s.fake and s.duration >= 15 and ns.NotifyExpiring then ns.NotifyExpiring(s.entry, s.expires) end
	else
		b:SetBackdropBorderColor(c[1], c[2], c[3], 1)
	end
	if o.timer then
		b.time:SetText(ns.Display.Format(left))
		timeColor(b.time, left)
	else
		b.time:SetText("")
	end
end

local function fillIcon(b, s, o, now)
	b.data = s
	b:SetSize(o.size, o.size)
	b.tex:SetTexture(s.icon)
	if b.tex.SetDesaturated then b.tex:SetDesaturated(s.missing == true) end
	b:SetAlpha(s.missing and 0.45 or 1)
	local c = COLORS[s.entry.cat] or COLORS.seen
	if s.missing then b:SetBackdropBorderColor(1, 0.2, 0.2, 1) else b:SetBackdropBorderColor(c[1], c[2], c[3], 1) end
	font(b.time, math.max(10, math.floor(o.size * 0.3)))
	font(b.count, math.max(10, math.floor(o.size * 0.32)))
	b.count:SetText(s.count and s.count > 1 and s.count or "")
	if b.cd then
		if not s.missing and s.duration > 0 and s.expires > 0 then
			b.cd:SetCooldown(s.expires - s.duration, s.duration)
			b.cd:Show()
		else
			b.cd:Hide()
		end
	end
	iconTime(b, now, o)
	b:EnableMouse(ns.Editing() or s.missing == true)
	b:Show()
end

-- In rows of `perRow`, each row centred; vertical: in columns instead.
local function layIcons(v, o, now)
	local n = #v.shown
	local size, gap = o.size, o.spacing
	local textH = o.timer and math.floor(size * 0.38) or 0
	local per = math.min(o.perRow, math.max(1, n))
	local lines = math.max(1, math.ceil(n / per))
	local stepX, stepY = size + gap, size + textH + gap
	if o.vertical then
		v.frame:SetSize(math.max(lines * stepX - gap, size), math.max(per * stepY - gap, size))
	else
		v.frame:SetSize(math.max(per * stepX - gap, size * 3), math.max(lines * stepY - gap, size))
	end
	for i, s in ipairs(v.shown) do
		local b = v.items[i] or newIcon(v, i)
		fillIcon(b, s, o, now)
		local line = math.floor((i - 1) / per)
		local inLine = math.min(per, n - line * per)
		local at = (i - 1) % per
		b:ClearAllPoints()
		if o.vertical then
			b:SetPoint("TOPLEFT", v.frame, "TOPLEFT", line * stepX, -at * stepY)
		else
			b:SetPoint("TOP", v.frame, "TOP", (at - (inLine - 1) / 2) * stepX, -line * stepY)
		end
	end
end

-- ---------------------------------------------------------------- bars

local function newBar(v, i)
	local b = CreateFrame("Frame", nil, v.frame, "BackdropTemplate")
	b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	b:SetBackdropColor(0, 0, 0, 0.55)
	b:SetBackdropBorderColor(0, 0, 0, 1)
	b.icon = b:CreateTexture(nil, "ARTWORK")
	b.icon:SetPoint("TOPLEFT", 1, -1)
	b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.bar = CreateFrame("StatusBar", nil, b)
	b.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	b.bar:SetMinMaxValues(0, 1)
	b.name = b.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.name:SetPoint("LEFT", 6, 0)
	b.name:SetJustifyH("LEFT")
	if b.name.SetWordWrap then b.name:SetWordWrap(false) end
	b.time = b.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.time:SetPoint("RIGHT", -6, 0)
	b.name:SetPoint("RIGHT", b.time, "LEFT", -4, 0)
	v:Hook(b)
	v.items[i] = b
	return b
end

local function barTime(b, now, o)
	local s = b.data
	if s.missing or s.expires == 0 or s.duration == 0 then
		b.bar:SetValue(s.missing and 0 or 1)
		b:SetBackdropBorderColor(0, 0, 0, 1)
		b.time:SetText("")
		return
	end
	if s.fake and s.expires <= now then s.expires = now + s.duration end -- stand-ins start again
	local left = math.max(0, s.expires - now)
	b.bar:SetValue(left / s.duration)
	if left > 0 and left < 10 then
		b:SetBackdropBorderColor(1, 0.25, 0.25, 1)
		if not s.fake and s.duration >= 15 and ns.NotifyExpiring then ns.NotifyExpiring(s.entry, s.expires) end
	else
		b:SetBackdropBorderColor(0, 0, 0, 1)
	end
	if o.timer then
		b.time:SetText(ns.Display.Format(left))
		timeColor(b.time, left)
	else
		b.time:SetText("")
	end
end

local function fillBar(b, s, o, now)
	b.data = s
	b:SetSize(o.width, o.height)
	local h = o.height - 2
	b.icon:SetShown(o.icon)
	b.icon:SetSize(h, h)
	b.icon:SetTexture(s.icon)
	if b.icon.SetDesaturated then b.icon:SetDesaturated(s.missing == true) end
	b.bar:ClearAllPoints()
	b.bar:SetPoint("TOPLEFT", o.icon and (h + 2) or 1, -1)
	b.bar:SetPoint("BOTTOMRIGHT", -1, 1)
	local c = COLORS[s.entry.cat] or COLORS.seen
	if s.missing then b.bar:SetStatusBarColor(0.35, 0.35, 0.35) else b.bar:SetStatusBarColor(c[1] * 0.8, c[2] * 0.8, c[3] * 0.8) end
	local fs = math.max(9, math.floor(o.height * 0.5))
	font(b.name, fs)
	font(b.time, fs)
	local stacks = (s.count and s.count > 1) and (" (x" .. s.count .. ")") or ""
	b.name:SetText(o.name and (ns.Name(s.entry) .. stacks) or (stacks ~= "" and ("x" .. s.count) or ""))
	if s.missing then b.name:SetTextColor(1, 0.45, 0.45) else b.name:SetTextColor(1, 1, 1) end
	b:SetAlpha(s.missing and 0.6 or 1)
	barTime(b, now, o)
	b:EnableMouse(ns.Editing() or s.missing == true)
	b:Show()
end

local function layBars(v, o, now)
	local n = #v.shown
	local step = o.height + o.spacing
	v.frame:SetSize(o.width, math.max(o.height, n * step - o.spacing))
	for i, s in ipairs(v.shown) do
		local b = v.items[i] or newBar(v, i)
		fillBar(b, s, o, now)
		b:ClearAllPoints()
		if o.up then
			b:SetPoint("BOTTOMLEFT", v.frame, "BOTTOMLEFT", 0, (i - 1) * step)
		else
			b:SetPoint("TOPLEFT", v.frame, "TOPLEFT", 0, -(i - 1) * step)
		end
	end
end

-- ---------------------------------------------------------------- both

function Viewer:Update(found, secret, has)
	local o = ns.ViewerOptions(self.mode)
	local editing = ns.Editing()
	-- Its real buffs; stand-ins in test mode, or in edit mode while it has none to be placed by.
	local live = ns.test and {} or ns.Shown(self.mode, found, secret, has)
	self.shown = (ns.test or (editing and #live == 0)) and ns.Sample(self.mode) or live
	local now = GetTime and GetTime() or 0
	if self.mode == "bar" then layBars(self, o, now) else layIcons(self, o, now) end
	for i = #self.shown + 1, #self.items do self.items[i]:Hide() end
	local f = self.frame
	f:SetAlpha(o.alpha / 100)
	f:EnableMouse(editing)
	f:SetBackdropColor(EDIT[1], EDIT[2], EDIT[3], editing and 0.18 or 0)
	f:SetBackdropBorderColor(EDIT[1], EDIT[2], EDIT[3], editing and 0.9 or 0)
	self.label:SetShown(editing)
	f:SetShown(#self.shown > 0)
end

function Viewer:Tick(now)
	local o = ns.ViewerOptions(self.mode)
	for i = 1, #self.shown do
		if self.mode == "bar" then barTime(self.items[i], now, o) else iconTime(self.items[i], now, o) end
	end
end

function ns.Display.Build()
	newViewer("icon", "CyclopBuffDisplay", "pos", { 0, 120 }, ns.L.icons)
	newViewer("bar", "CyclopBuffBars", "barPos", { 260, -60 }, ns.L.bars)
	local ticker = CreateFrame("Frame")
	ticker:SetScript("OnUpdate", function(_, elapsed)
		throttle = throttle + (elapsed or 0)
		if throttle < 0.1 then return end
		throttle = 0
		local now = GetTime and GetTime() or 0
		for _, v in pairs(viewers) do
			if v.frame:IsShown() then v:Tick(now) end
		end
	end)
	ns.Display.ticker = ticker
end

function ns.Display.Place()
	for _, v in pairs(viewers) do v:Place() end
end

function ns.Display.Update()
	local found, secret, has = ns.Active() -- the auras, read once for both viewers
	for _, v in pairs(viewers) do v:Update(found, secret, has) end
end

function ns.Display.Count(mode) return #viewers[mode or "icon"].shown end
