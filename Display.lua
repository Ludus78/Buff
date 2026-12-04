-- Buff: the chosen buffs, big, in the middle of the screen: icon, time left under it, stacks, a border
-- coloured by category, the missing ones greyed. Locked (the default), it lets clicks through;
-- unlocked (/buff unlock or the window), it is dragged anywhere and the place is kept.

local ADDON, ns = ...

local PER_ROW = 10

-- A border per category, so a glance says which kind of buff it is.
local COLORS = {
	self = { 0.3, 0.9, 0.3 }, cd = { 1, 0.3, 0.9 }, group = { 0.3, 0.6, 1 }, food = { 1, 0.6, 0.2 },
	flask = { 0.7, 0.4, 1 }, potion = { 1, 0.25, 0.25 }, scroll = { 0.85, 0.75, 0.55 },
	world = { 1, 0.82, 0 }, xp = { 0.4, 1, 0.9 }, seen = { 0.7, 0.7, 0.7 },
}

local holder, label
local icons = {}
local shown = {}
local throttle = 0

ns.Display = {}

local function db() return ns.db end

local function savePlace()
	local point, _, rel, x, y = holder:GetPoint()
	db().pos = { point, rel, x, y }
end

local function startMove() if not db().locked then holder:StartMoving() end end
local function stopMove()
	holder:StopMovingOrSizing()
	savePlace()
end

-- 1h, 12m, 3:05, 42: the time left, as short as it gets.
function ns.Display.Format(left)
	if left >= 3600 then return string.format("%dh", math.floor(left / 3600 + 0.5)) end
	if left >= 600 then return string.format("%dm", math.floor(left / 60 + 0.5)) end
	if left >= 60 then return string.format("%d:%02d", math.floor(left / 60), math.floor(left % 60)) end
	return string.format("%d", math.floor(left + 0.5))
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
	if not done then
		GameTooltip:AddLine(ns.Name(s.entry), 1, 0.82, 0)
	end
	if s.missing then
		GameTooltip:AddLine(ns.L.missingTip, 1, 0.3, 0.3)
		GameTooltip:AddLine(ns.L.clickTip, 0.7, 0.7, 0.7)
	end
	GameTooltip:Show()
end

local function newIcon(i)
	local b = CreateFrame("Frame", nil, holder, "BackdropTemplate")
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
	b.time = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	b.time:SetPoint("TOP", b, "BOTTOM", 0, -2)
	b.count = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
	b.count:SetPoint("BOTTOMRIGHT", -3, 3)
	b:SetScript("OnEnter", tooltip)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:SetScript("OnMouseUp", function(self, button)
		if button == "RightButton" and self.data and self.data.missing then
			db().notMissing[self.data.entry.key] = true
			ns.Refresh()
		end
	end)
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", startMove)
	b:SetScript("OnDragStop", stopMove)
	icons[i] = b
	return b
end

local function font(fs, size)
	local path = fs:GetFont()
	if path then fs:SetFont(path, size, "OUTLINE") end
end

local function setTime(b, now)
	local s = b.data
	if s.missing or s.expires == 0 or s.duration == 0 then
		b.time:SetText("")
		return
	end
	local left = math.max(0, s.expires - now)
	b.time:SetText(ns.Display.Format(left))
	if left < 10 then b.time:SetTextColor(1, 0.25, 0.25) elseif left < 60 then b.time:SetTextColor(1, 0.82, 0) else b.time:SetTextColor(1, 1, 1) end
end

local function fill(b, s, size, now)
	b.data = s
	b:SetSize(size, size)
	b.tex:SetTexture(s.icon)
	if b.tex.SetDesaturated then b.tex:SetDesaturated(s.missing == true) end
	b:SetAlpha(s.missing and 0.45 or 1)
	local c = COLORS[s.entry.cat] or COLORS.seen
	if s.missing then b:SetBackdropBorderColor(1, 0.2, 0.2, 1) else b:SetBackdropBorderColor(c[1], c[2], c[3], 1) end
	font(b.time, math.max(10, math.floor(size * 0.3)))
	font(b.count, math.max(10, math.floor(size * 0.32)))
	b.count:SetText(s.count and s.count > 1 and s.count or "")
	if b.cd then
		if not s.missing and s.duration > 0 and s.expires > 0 then
			b.cd:SetCooldown(s.expires - s.duration, s.duration)
			b.cd:Show()
		else
			b.cd:Hide()
		end
	end
	setTime(b, now)
	local unlocked = not db().locked
	b:EnableMouse(unlocked)
	b:Show()
end

function ns.Display.Place()
	holder:ClearAllPoints()
	local p = db().pos
	if p then holder:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else holder:SetPoint("CENTER", UIParent, "CENTER", 0, 120) end
end

function ns.Display.Build()
	holder = CreateFrame("Frame", "CyclopBuffDisplay", UIParent, "BackdropTemplate")
	holder:SetMovable(true)
	holder:SetClampedToScreen(true)
	holder:SetFrameStrata("MEDIUM")
	holder:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	holder:RegisterForDrag("LeftButton")
	holder:SetScript("OnDragStart", startMove)
	holder:SetScript("OnDragStop", stopMove)
	label = holder:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	label:SetPoint("BOTTOM", holder, "TOP", 0, 4)
	label:SetText(ns.L.drag)
	ns.Display.Place()
	holder:SetScript("OnUpdate", function(_, elapsed)
		throttle = throttle + (elapsed or 0)
		if throttle < 0.1 then return end
		throttle = 0
		local now = GetTime and GetTime() or 0
		for i = 1, #shown do setTime(icons[i], now) end
	end)
	holder:Hide()
end

function ns.Display.Update()
	if not holder then return end
	shown = ns.test and ns.Sample() or ns.Shown()
	local size = db().size
	local gap = math.floor(size * 0.15) + 2
	local rowH = size + math.floor(size * 0.35) + gap
	local perRow = math.min(PER_ROW, math.max(1, #shown))
	local rows = math.max(1, math.ceil(#shown / perRow))
	local width = perRow * size + (perRow - 1) * gap
	holder:SetSize(math.max(width, size * 3), rows * rowH)
	local now = GetTime and GetTime() or 0
	for i, s in ipairs(shown) do
		local b = icons[i] or newIcon(i)
		fill(b, s, size, now)
		local row = math.floor((i - 1) / perRow)
		local inRow = math.min(perRow, #shown - row * perRow)
		local col = (i - 1) % perRow
		-- Each row centred on the frame's middle.
		local x = (col - (inRow - 1) / 2) * (size + gap)
		b:ClearAllPoints()
		b:SetPoint("TOP", holder, "TOP", x, -row * rowH)
	end
	for i = #shown + 1, #icons do icons[i]:Hide() end
	local unlocked = not db().locked
	holder:EnableMouse(unlocked)
	holder:SetBackdropColor(0, 0, 0, unlocked and 0.35 or 0)
	holder:SetBackdropBorderColor(1, 0.82, 0, unlocked and 0.8 or 0)
	label:SetShown(unlocked)
	holder:SetShown(#shown > 0 or unlocked)
end

function ns.Display.Count() return #shown end
