-- Buff: the window (/buff). The categories on the left, their buffs on the right, each one ticked to be
-- shown or not; a search through all of them; lock, size, the missing ones and the test on top.

local ADDON, ns = ...

local W, H = 560, 480
local ROW = 24
local GOLD = { 1, 0.82, 0.45 }
local MISSING = { group = true, food = true, flask = true, xp = true }

local frame, scroll, content, search, sizeText, lockBox, missingBox, alertHead, emptyText
local catButtons = {}
local rows = {}
local current = "group"

ns.Options = {}

local function db() return ns.db end

local function button(parent, text, w)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 22)
	b:SetText(text)
	return b
end

local function check(parent, text, onClick)
	local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	c:SetSize(24, 24)
	if text then
		c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		c.label:SetPoint("LEFT", c, "RIGHT", 2, 0)
		c.label:SetText(text)
	end
	c:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
	return c
end

-- The buffs the list shows: the search's, through every category, or the category's.
local function listed()
	local text = search and search:GetText() or ""
	text = strlower(strtrim(text or ""))
	if text == "" then return ns.Entries(current) end
	local out = {}
	for _, c in ipairs(ns.CATEGORIES) do
		for _, e in ipairs(ns.Entries(c.key)) do
			if string.find(strlower(ns.Name(e)), text, 1, true) or string.find(strlower(e.name), text, 1, true) then
				out[#out + 1] = e
			end
		end
	end
	return out
end

local function row(i)
	if rows[i] then return rows[i] end
	local r = CreateFrame("Frame", nil, content)
	r:SetSize(300, ROW)
	r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
	r.box = check(r, nil, function(on) ns.SetEnabled(r.entry, on) end)
	r.box:SetPoint("LEFT", 0, 0)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(ROW - 4, ROW - 4)
	r.icon:SetPoint("LEFT", r.box, "RIGHT", 2, 0)
	r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
	r.text:SetJustifyH("LEFT")
	r.alert = check(r, nil, function(on) db().notMissing[r.entry.key] = (not on) or nil; ns.Refresh() end)
	r.alert:SetPoint("RIGHT", r, "RIGHT", 0, 0)
	r:EnableMouse(true)
	r:SetScript("OnEnter", function(self)
		local id = self.entry and self.entry.ids[1]
		if not id then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if not (GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, id)) then
			GameTooltip:AddLine(ns.Name(self.entry))
		end
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	rows[i] = r
	return r
end

local function count(cat)
	local on, all = 0, 0
	for _, e in ipairs(ns.Entries(cat)) do
		all = all + 1
		if ns.Enabled(e) then on = on + 1 end
	end
	return on, all
end

function ns.Options.Refresh()
	if not frame or not frame:IsShown() then return end
	lockBox:SetChecked(db().locked)
	missingBox:SetChecked(db().missing == true)
	sizeText:SetText(string.format(ns.L.size, db().size))
	for _, b in ipairs(catButtons) do
		local on, all = count(b.cat.key)
		b:SetText(string.format("%s (%d/%d)", ns.CategoryName(b.cat), on, all))
		if b.LockHighlight then
			if b.cat.key == current then b:LockHighlight() else b:UnlockHighlight() end
		end
	end
	local list = listed()
	local w = math.max(200, (scroll:GetWidth() or 300) - 4)
	for i, e in ipairs(list) do
		local r = row(i)
		r.entry = e
		r:SetWidth(w)
		r.box:SetChecked(ns.Enabled(e))
		r.icon:SetTexture(ns.Icon(e))
		r.text:SetText(ns.Name(e))
		r.alert:SetShown(db().missing == true and MISSING[e.cat] == true)
		r.alert:SetChecked(not db().notMissing[e.key])
		r:Show()
	end
	for i = #list + 1, #rows do rows[i]:Hide() end
	content:SetHeight(math.max(1, #list * ROW))
	alertHead:SetShown(db().missing == true)
	emptyText:SetShown(#list == 0 and current == "seen")
end

local function setAll(on)
	for _, e in ipairs(listed()) do
		if e.cat == "seen" then db().on[e.key] = on or nil else db().off[e.key] = (not on) or nil end
	end
	ns.Refresh()
end

function ns.Options.Build()
	frame = CreateFrame("Frame", "CyclopBuffOptions", UIParent, "BackdropTemplate")
	frame:SetSize(W, H)
	frame:SetPoint("CENTER")
	frame:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
		edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 26,
		insets = { left = 8, right = 8, top = 8, bottom = 8 },
	})
	frame:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
	frame:SetFrameStrata("DIALOG")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
	frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	frame:SetScript("OnShow", function() ns.Options.Refresh() end)
	if UISpecialFrames then table.insert(UISpecialFrames, "CyclopBuffOptions") end -- Esc closes it

	local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOP", 0, -16)
	title:SetText(ns.L.title)
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -4, -4)

	-- The top: lock, missing, size, test.
	lockBox = check(frame, ns.L.lock, function(on) db().locked = on; ns.Refresh() end)
	lockBox:SetPoint("TOPLEFT", 18, -40)
	missingBox = check(frame, ns.L.missing, function(on) db().missing = on; ns.Refresh() end)
	missingBox:SetPoint("TOPLEFT", 18, -64)
	local test = button(frame, ns.L.test, 70)
	test:SetPoint("TOPRIGHT", -20, -42)
	test:SetScript("OnClick", function() SlashCmdList.CYCLOPBUFF("test") end)
	local plus = button(frame, "+", 26)
	plus:SetPoint("RIGHT", test, "LEFT", -10, 0)
	local minus = button(frame, "-", 26)
	minus:SetPoint("RIGHT", plus, "LEFT", -76, 0)
	sizeText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	sizeText:SetPoint("LEFT", minus, "RIGHT", 4, 0)
	sizeText:SetPoint("RIGHT", plus, "LEFT", -4, 0)
	local function resize(d)
		db().size = math.max(24, math.min(128, db().size + d))
		ns.Refresh()
	end
	plus:SetScript("OnClick", function() resize(4) end)
	minus:SetScript("OnClick", function() resize(-4) end)

	-- The categories, on the left.
	for i, c in ipairs(ns.CATEGORIES) do
		local b = button(frame, ns.CategoryName(c), 180)
		b.cat = c
		b:SetPoint("TOPLEFT", 16, -96 - (i - 1) * 26)
		b:SetScript("OnClick", function()
			current = c.key
			search:SetText("")
			ns.Options.Refresh()
		end)
		catButtons[i] = b
	end

	-- The search, All and None, above the list.
	search = CreateFrame("EditBox", "CyclopBuffSearch", frame, "InputBoxTemplate")
	search:SetSize(150, 20)
	search:SetAutoFocus(false)
	search:SetPoint("TOPLEFT", 212, -98)
	search:SetScript("OnTextChanged", function() ns.Options.Refresh() end)
	search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	hint:SetPoint("BOTTOMLEFT", search, "TOPLEFT", 0, 2)
	hint:SetText(ns.L.search)
	local none = button(frame, ns.L.none, 60)
	none:SetPoint("TOPRIGHT", -36, -96)
	none:SetScript("OnClick", function() setAll(false) end)
	local all = button(frame, ns.L.all, 60)
	all:SetPoint("RIGHT", none, "LEFT", -4, 0)
	all:SetScript("OnClick", function() setAll(true) end)
	alertHead = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	alertHead:SetPoint("TOPRIGHT", -34, -122)
	alertHead:SetText(ns.L.missingTip)

	-- The list.
	scroll = CreateFrame("ScrollFrame", "CyclopBuffScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 210, -136)
	scroll:SetPoint("BOTTOMRIGHT", -34, 18)
	content = CreateFrame("Frame", nil, scroll)
	content:SetSize(300, 1)
	scroll:SetScrollChild(content)
	emptyText = content:CreateFontString(nil, "OVERLAY", "GameFontDisable")
	emptyText:SetPoint("TOPLEFT", 4, -4)
	emptyText:SetWidth(300)
	emptyText:SetJustifyH("LEFT")
	emptyText:SetText(ns.L.noneSeen)

	frame:Hide()
end

function ns.Options.Toggle()
	if not frame then return end
	frame:SetShown(not frame:IsShown())
	ns.Options.Refresh()
end
