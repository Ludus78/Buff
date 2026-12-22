-- Buff: the settings window (/buff), after the game's Cooldown Manager. The categories on the left;
-- in the middle, the category's buffs in three sections, "Tracked buffs" (icons), "Tracked bars" and
-- "Not displayed": a buff is dragged from one to another, or within one to set its order, and a
-- right-click gives the same choices. On the right, each viewer's display settings, edit mode, test.

local ADDON, ns = ...

local W, H = 800, 616
local SLOT, GAP = 38, 6
local CENTER_W = 336
local PER_ROW = math.floor((CENTER_W - 8 + GAP) / (SLOT + GAP))
local GOLD = { 1, 0.82, 0.25 }
local DIM = { 0.62, 0.62, 0.66 }

local frame, scroll, content, search, menu, ghost, editButton
local tabs, slots, sections, controls = {}, {}, {}, {}
local current = "group"
local dragging

ns.Options = {}

local function db() return ns.db end

-- ---------------------------------------------------------------- small pieces

local function flat(f, r, g, b, a, er, eg, eb, ea)
	f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	f:SetBackdropColor(r, g, b, a)
	f:SetBackdropBorderColor(er or 0, eg or 0, eb or 0, ea or 0)
end

local function text(parent, template, r, g, b)
	local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
	if r then fs:SetTextColor(r, g, b) end
	return fs
end

local function button(parent, label, w, h)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, h or 22)
	b:SetText(label)
	return b
end

local function check(parent, label, onClick)
	local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	c:SetSize(22, 22)
	c.label = text(parent, "GameFontHighlightSmall")
	c.label:SetPoint("LEFT", c, "RIGHT", 2, 0)
	c.label:SetText(label)
	c:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
	return c
end

-- ---------------------------------------------------------------- what the middle lists

local function searching()
	local t = search and search:GetText() or ""
	t = strlower(strtrim(t or ""))
	return t ~= "" and t or nil
end

-- The buffs of a section: the category's in that mode, or the search's through every category.
local function listed(mode)
	local q = searching()
	if not q then return ns.Entries(current, mode) end
	local out = {}
	for _, c in ipairs(ns.CATEGORIES) do
		for _, e in ipairs(ns.Entries(c.key, mode)) do
			if string.find(strlower(ns.Name(e)), q, 1, true) or string.find(strlower(e.name), q, 1, true) then
				out[#out + 1] = e
			end
		end
	end
	return out
end

-- ---------------------------------------------------------------- the right-click menu

local function closeMenu() if menu then menu:Hide() end end

local function openMenu(slot)
	local e = slot.entry
	menu.entry, menu.slot = e, slot
	local mode = ns.Track(e)
	for _, item in ipairs(menu.items) do
		if item.mode then
			item.mark:SetShown(item.mode == mode)
			item:Show()
		end
	end
	local canMiss = ns.CAN_MISS[e.cat] == true
	menu.alerts:SetShown(canMiss)
	menu.alerts:SetChecked(ns.Alerts(e))
	menu.alerts.label:SetShown(canMiss)
	menu.title:SetText(ns.Name(e))
	menu:SetHeight(canMiss and 124 or 100)
	menu:ClearAllPoints()
	menu:SetPoint("TOPLEFT", slot, "BOTTOMRIGHT", -6, 6)
	menu:Show()
end

local function buildMenu()
	menu = CreateFrame("Frame", nil, frame, "BackdropTemplate")
	flat(menu, 0.05, 0.05, 0.07, 0.97, 0.35, 0.35, 0.4, 1)
	menu:SetSize(186, 124)
	menu:SetFrameStrata("FULLSCREEN_DIALOG")
	menu:EnableMouse(true)
	menu.title = text(menu, "GameFontNormalSmall", GOLD[1], GOLD[2], GOLD[3])
	menu.title:SetPoint("TOPLEFT", 10, -8)
	menu.title:SetPoint("RIGHT", -10, 0)
	menu.title:SetJustifyH("LEFT")
	menu.items = {}
	local labels = { icon = ns.L.asIcon, bar = ns.L.asBar, none = ns.L.asNone }
	for i, mode in ipairs(ns.MODES) do
		local b = CreateFrame("Button", nil, menu)
		b:SetSize(170, 22)
		b:SetPoint("TOPLEFT", 8, -24 - (i - 1) * 22)
		b.mode = mode
		b.mark = b:CreateTexture(nil, "ARTWORK")
		b.mark:SetSize(14, 14)
		b.mark:SetPoint("LEFT", 2, 0)
		b.mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
		b.label = text(b, "GameFontHighlightSmall")
		b.label:SetPoint("LEFT", 20, 0)
		b.label:SetText(labels[mode])
		b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		b:SetScript("OnClick", function()
			closeMenu()
			-- Its own mode again keeps its place; another one puts it last there.
			if menu.entry and ns.Track(menu.entry) ~= mode then ns.Move(menu.entry, mode) end
		end)
		menu.items[i] = b
	end
	menu.alerts = check(menu, ns.L.alerts, function(on)
		if menu.entry then ns.SetAlerts(menu.entry, on) end
	end)
	menu.alerts:SetPoint("TOPLEFT", 8, -94)
	menu:Hide()
end

-- ---------------------------------------------------------------- dragging

-- Where the cursor is, in the ghost's scale.
local function cursor()
	if not GetCursorPosition then return 0, 0 end
	local x, y = GetCursorPosition()
	local s = UIParent:GetEffectiveScale() or 1
	return x / s, y / s
end

-- The buff dragged is kept apart from its slot: a refresh during the drag gives the slot another one.
local dragEntry

local function startDrag(slot)
	closeMenu()
	dragging, dragEntry = slot, slot.entry
	slot:SetAlpha(0.3)
	ghost.tex:SetTexture(ns.Icon(dragEntry))
	ghost:Show()
end

local function cancelDrag()
	if dragging then dragging:SetAlpha(1) end
	dragging, dragEntry = nil, nil
	ghost:Hide()
end

-- Dropped on a buff: before it, in its section. Dropped on a section: last in it. Dropped on itself,
-- or outside the list's visible part: nothing.
local function stopDrag()
	local from, e = dragging, dragEntry
	cancelDrag()
	if not from or not e or from:IsMouseOver() or not scroll:IsMouseOver() then return end
	for _, s in ipairs(slots) do
		if s ~= from and s:IsVisible() and s.entry and s:IsMouseOver() then
			if s.mode == "none" then ns.Move(e, "none") else ns.Move(e, s.mode, s.entry) end
			return
		end
	end
	for _, sec in ipairs(sections) do
		if sec.area:IsVisible() and sec.area:IsMouseOver() then
			ns.Move(e, sec.mode)
			return
		end
	end
end

local function slotTooltip(slot)
	local e = slot.entry
	GameTooltip:SetOwner(slot, "ANCHOR_RIGHT")
	local id = e.ids[1]
	if not (id and GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, id)) then
		GameTooltip:AddLine(ns.Name(e), 1, 1, 1)
	end
	for _, c in ipairs(ns.CATEGORIES) do
		if c.key == e.cat then GameTooltip:AddLine(ns.CategoryName(c), DIM[1], DIM[2], DIM[3]) end
	end
	GameTooltip:AddLine(ns.L.dragTip, 0.25, 0.65, 1)
	GameTooltip:Show()
end

local function newSlot(i)
	local s = CreateFrame("Button", nil, content, "BackdropTemplate")
	s:SetSize(SLOT, SLOT)
	s:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
	s.tex = s:CreateTexture(nil, "ARTWORK")
	s.tex:SetPoint("TOPLEFT", 1, -1)
	s.tex:SetPoint("BOTTOMRIGHT", -1, 1)
	s.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	s:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	s:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	s:RegisterForDrag("LeftButton")
	s:SetScript("OnDragStart", startDrag)
	s:SetScript("OnDragStop", stopDrag)
	s:SetScript("OnClick", function(self, which)
		if which == "RightButton" then
			openMenu(self)
		elseif self.mode == "none" then
			ns.Move(self.entry, "icon") -- a click on a buff not displayed tracks it
		end
	end)
	s:SetScript("OnEnter", slotTooltip)
	s:SetScript("OnLeave", function() GameTooltip:Hide() end)
	slots[i] = s
	return s
end

-- ---------------------------------------------------------------- the three sections

local function newSection(mode, title, tip, actionLabel, actionMode)
	local sec = { mode = mode }
	sec.title = text(content, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	sec.title:SetText(title)
	sec.count = text(content, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	sec.count:SetPoint("LEFT", sec.title, "RIGHT", 6, 0)
	sec.tip = text(content, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	sec.tip:SetText(tip)
	sec.tip:SetJustifyH("LEFT")
	sec.tip:SetPoint("TOPLEFT", sec.title, "BOTTOMLEFT", 0, -3)
	sec.action = button(content, actionLabel, 104, 20)
	sec.action:SetScript("OnClick", function() ns.MoveAll(listed(mode), actionMode) end)
	sec.area = CreateFrame("Frame", nil, content, "BackdropTemplate")
	flat(sec.area, 0, 0, 0, 0.35, 1, 1, 1, 0.08)
	sec.empty = text(sec.area, "GameFontDisableSmall")
	sec.empty:SetPoint("CENTER")
	sec.empty:SetText(ns.L.dropHere)
	sections[#sections + 1] = sec
	return sec
end

-- Lays one section from `y` down; returns where the next starts.
local function laySection(sec, y, used)
	local list = listed(sec.mode)
	sec.title:ClearAllPoints()
	sec.title:SetPoint("TOPLEFT", content, "TOPLEFT", 4, y)
	sec.count:SetText(#list)
	sec.action:ClearAllPoints()
	sec.action:SetPoint("TOPRIGHT", content, "TOPLEFT", CENTER_W - 4, y + 2)
	sec.action:SetShown(#list > 0)
	local rows = math.max(1, math.ceil(#list / PER_ROW))
	local h = rows * (SLOT + GAP) + GAP
	sec.area:ClearAllPoints()
	sec.area:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y - 36)
	sec.area:SetSize(CENTER_W, h)
	sec.empty:SetShown(#list == 0)
	if #list == 0 and sec.mode == "none" then
		sec.empty:SetText(current == "seen" and not searching() and ns.L.noneSeen or ns.L.empty)
	elseif #list == 0 then
		sec.empty:SetText(ns.L.dropHere)
	end
	sec.empty:SetWidth(CENTER_W - 20)
	for i, e in ipairs(list) do
		used = used + 1
		local s = slots[used] or newSlot(used)
		s.entry, s.mode = e, sec.mode
		local col, row = (i - 1) % PER_ROW, math.floor((i - 1) / PER_ROW)
		s:ClearAllPoints()
		s:SetPoint("TOPLEFT", sec.area, "TOPLEFT", GAP + col * (SLOT + GAP), -GAP - row * (SLOT + GAP))
		s.tex:SetTexture(ns.Icon(e))
		local tracked = sec.mode ~= "none"
		if s.tex.SetDesaturated then s.tex:SetDesaturated(not tracked) end
		s.tex:SetAlpha(tracked and 1 or 0.55)
		local c = ns.COLORS[e.cat] or ns.COLORS.seen
		if tracked then s:SetBackdropBorderColor(c[1], c[2], c[3], 1) else s:SetBackdropBorderColor(0.3, 0.3, 0.32, 1) end
		s:SetAlpha(dragEntry == e and 0.3 or 1)
		s:Show()
	end
	return y - 36 - h - 18, used
end

-- ---------------------------------------------------------------- the display settings

-- A setting with - and + : `key` of the viewer's settings, from `min` to `max` by `step`.
local function stepper(parent, mode, label, key, min, max, step, y)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(196, 22)
	row:SetPoint("TOPLEFT", 0, y)
	local l = text(row, "GameFontHighlightSmall")
	l:SetPoint("LEFT", 0, 0)
	l:SetText(label)
	local plus = button(row, "+", 22, 20)
	plus:SetPoint("RIGHT", 0, 0)
	local value = text(row, "GameFontHighlightSmall")
	value:SetPoint("RIGHT", plus, "LEFT", -2, 0)
	value:SetWidth(36)
	local minus = button(row, "-", 22, 20)
	minus:SetPoint("RIGHT", value, "LEFT", -2, 0)
	local function change(d)
		local o = ns.ViewerOptions(mode)
		o[key] = math.max(min, math.min(max, o[key] + d))
		ns.Refresh()
	end
	plus:SetScript("OnClick", function() change(step) end)
	minus:SetScript("OnClick", function() change(-step) end)
	controls[#controls + 1] = function() value:SetText(ns.ViewerOptions(mode)[key]) end
	return y - 24
end

-- A setting of two values, shown as a button that flips it.
local function flip(parent, mode, label, key, offText, onText, y)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(196, 22)
	row:SetPoint("TOPLEFT", 0, y)
	local l = text(row, "GameFontHighlightSmall")
	l:SetPoint("LEFT", 0, 0)
	l:SetText(label)
	local b = button(row, offText, 98, 20)
	b:SetPoint("RIGHT", 0, 0)
	b:SetScript("OnClick", function()
		local o = ns.ViewerOptions(mode)
		o[key] = not o[key]
		ns.Refresh()
	end)
	controls[#controls + 1] = function() b:SetText(ns.ViewerOptions(mode)[key] and onText or offText) end
	return y - 24
end

local function toggle(parent, mode, label, key, y)
	local c = check(parent, label, function(on)
		ns.ViewerOptions(mode)[key] = on
		ns.Refresh()
	end)
	c:SetPoint("TOPLEFT", -3, y)
	controls[#controls + 1] = function() c:SetChecked(ns.ViewerOptions(mode)[key] == true) end
	return y - 22
end

local function heading(parent, label, y)
	local t = text(parent, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	t:SetPoint("TOPLEFT", 0, y)
	t:SetText(label)
	local line = parent:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(1, 1, 1, 0.1)
	line:SetSize(196, 1)
	line:SetPoint("TOPLEFT", 0, y - 18)
	return y - 26
end

local function buildDisplay(panel)
	local y = 0
	y = heading(panel, ns.L.icons, y)
	y = stepper(panel, "icon", ns.L.size, "size", 24, 128, 4, y)
	y = stepper(panel, "icon", ns.L.spacing, "spacing", 0, 40, 2, y)
	y = stepper(panel, "icon", ns.L.perRow, "perRow", 1, 20, 1, y)
	y = stepper(panel, "icon", ns.L.alpha, "alpha", 10, 100, 10, y)
	y = flip(panel, "icon", ns.L.orient, "vertical", ns.L.horizontal, ns.L.vertical, y)
	y = toggle(panel, "icon", ns.L.timer, "timer", y)
	y = toggle(panel, "icon", ns.L.missing, "missing", y)
	y = heading(panel, ns.L.bars, y - 10)
	y = stepper(panel, "bar", ns.L.width, "width", 100, 500, 20, y)
	y = stepper(panel, "bar", ns.L.height, "height", 14, 48, 2, y)
	y = stepper(panel, "bar", ns.L.spacing, "spacing", 0, 20, 1, y)
	y = stepper(panel, "bar", ns.L.alpha, "alpha", 10, 100, 10, y)
	y = flip(panel, "bar", ns.L.grow, "up", ns.L.growDown, ns.L.growUp, y)
	y = toggle(panel, "bar", ns.L.name, "name", y)
	y = toggle(panel, "bar", ns.L.icon, "icon", y)
	y = toggle(panel, "bar", ns.L.timer, "timer", y)
	y = toggle(panel, "bar", ns.L.missing, "missing", y)
	local soundCheck = check(panel, ns.L.expiringSound, function(on)
		db().sound = on
		ns.Refresh()
	end)
	soundCheck:SetPoint("TOPLEFT", -3, y - 6)
	controls[#controls + 1] = function() soundCheck:SetChecked(db().sound == true) end
end

-- ---------------------------------------------------------------- the categories

local function tracked(cat)
	local n, all = 0, 0
	for _, e in ipairs(ns.Entries(cat)) do
		all = all + 1
		if ns.Enabled(e) then n = n + 1 end
	end
	return n, all
end

local function newTab(i, c, rail)
	local t = CreateFrame("Button", nil, rail, "BackdropTemplate")
	t:SetSize(176, 30)
	t:SetPoint("TOPLEFT", 0, -(i - 1) * 32)
	flat(t, 1, 1, 1, 0)
	t.cat = c
	t.bar = t:CreateTexture(nil, "ARTWORK")
	t.bar:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
	t.bar:SetSize(3, 30)
	t.bar:SetPoint("LEFT")
	t.icon = t:CreateTexture(nil, "ARTWORK")
	t.icon:SetSize(22, 22)
	t.icon:SetPoint("LEFT", 9, 0)
	t.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	t.name = text(t, "GameFontHighlightSmall")
	t.name:SetPoint("LEFT", t.icon, "RIGHT", 7, 0)
	t.name:SetJustifyH("LEFT")
	t.name:SetText(ns.CategoryName(c))
	t.count = text(t, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	t.count:SetPoint("RIGHT", -8, 0)
	t.name:SetPoint("RIGHT", t.count, "LEFT", -4, 0)
	t:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
	t:SetScript("OnClick", function()
		current = c.key
		search:SetText("")
		search:ClearFocus()
		closeMenu()
		scroll:SetVerticalScroll(0)
		ns.Options.Refresh()
	end)
	tabs[i] = t
end

-- ---------------------------------------------------------------- refresh

function ns.Options.Refresh()
	if not frame or not frame:IsShown() then return end
	local q = searching()
	for _, t in ipairs(tabs) do
		local n, all = tracked(t.cat.key)
		t.count:SetText(n .. "/" .. all)
		local first = ns.Entries(t.cat.key)[1]
		t.icon:SetTexture(first and ns.Icon(first) or "Interface\\Icons\\INV_Misc_QuestionMark")
		local on = not q and t.cat.key == current
		t.bar:SetShown(on)
		t:SetBackdropColor(1, 1, 1, on and 0.08 or 0)
		t.name:SetTextColor(on and 1 or 0.85, on and 0.82 or 0.85, on and 0.25 or 0.85)
	end
	local y, used = -4, 0
	for _, sec in ipairs(sections) do y, used = laySection(sec, y, used) end
	for i = used + 1, #slots do slots[i]:Hide() end
	-- A menu whose buff left its slot closes.
	if menu:IsShown() and (not menu.slot:IsShown() or menu.slot.entry ~= menu.entry) then closeMenu() end
	content:SetHeight(math.max(1, -y))
	for _, update in ipairs(controls) do update() end
	editButton:SetText(ns.Editing() and ns.L.editOn or ns.L.editMode)
end

-- ---------------------------------------------------------------- the window

function ns.Options.Build()
	frame = CreateFrame("Frame", "CyclopBuffOptions", UIParent, "BackdropTemplate")
	frame:SetSize(W, H)
	frame:SetPoint("CENTER")
	flat(frame, 0.055, 0.055, 0.07, 0.96, 0.32, 0.3, 0.26, 1)
	frame:SetFrameStrata("DIALOG")
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
	frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	frame:SetScript("OnMouseDown", function() closeMenu() end) -- a click elsewhere closes the menu
	frame:SetScript("OnShow", function() ns.Options.Refresh() end)
	frame:SetScript("OnHide", function()
		closeMenu()
		cancelDrag() -- closed mid-drag (Esc): nothing moves
	end)
	if UISpecialFrames then table.insert(UISpecialFrames, "CyclopBuffOptions") end -- Esc closes it

	-- A title band.
	local band = frame:CreateTexture(nil, "BORDER")
	band:SetColorTexture(1, 1, 1, 0.04)
	band:SetPoint("TOPLEFT", 1, -1)
	band:SetPoint("TOPRIGHT", -1, -1)
	band:SetHeight(40)
	local logo = frame:CreateTexture(nil, "ARTWORK")
	logo:SetSize(24, 24)
	logo:SetPoint("TOPLEFT", 14, -8)
	logo:SetTexture("Interface\\Icons\\Spell_Holy_WordFortitude")
	logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local title = text(frame, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
	title:SetPoint("LEFT", logo, "RIGHT", 8, 0)
	title:SetText(ns.L.title)
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", 2, 2)

	-- Left: the search, then the categories.
	search = CreateFrame("EditBox", "CyclopBuffSearch", frame, "InputBoxTemplate")
	search:SetSize(166, 22)
	search:SetAutoFocus(false)
	search:SetPoint("TOPLEFT", 22, -54)
	search:SetScript("OnTextChanged", function() closeMenu(); ns.Options.Refresh() end)
	search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	local hint = text(search, "GameFontDisableSmall")
	hint:SetPoint("LEFT", 2, 0)
	hint:SetText(ns.L.search)
	search:SetScript("OnEditFocusGained", function() hint:Hide() end)
	search:SetScript("OnEditFocusLost", function(self) hint:SetShown((self:GetText() or "") == "") end)
	local rail = CreateFrame("Frame", nil, frame)
	rail:SetSize(176, #ns.CATEGORIES * 32)
	rail:SetPoint("TOPLEFT", 14, -86)
	for i, c in ipairs(ns.CATEGORIES) do newTab(i, c, rail) end

	local split = frame:CreateTexture(nil, "ARTWORK")
	split:SetColorTexture(1, 1, 1, 0.07)
	split:SetSize(1, H - 56)
	split:SetPoint("TOPLEFT", 200, -48)

	-- Middle: the three sections, scrolled.
	scroll = CreateFrame("ScrollFrame", "CyclopBuffScroll", frame, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 214, -54)
	scroll:SetSize(CENTER_W, H - 70)
	content = CreateFrame("Frame", nil, scroll)
	content:SetSize(CENTER_W, 1)
	scroll:SetScrollChild(content)
	newSection("icon", ns.L.icons, ns.L.iconsTip, ns.L.hideAll, "none")
	newSection("bar", ns.L.bars, ns.L.barsTip, ns.L.hideAll, "none")
	newSection("none", ns.L.none, ns.L.noneTip, ns.L.showAll, "icon")

	local split2 = frame:CreateTexture(nil, "ARTWORK")
	split2:SetColorTexture(1, 1, 1, 0.07)
	split2:SetSize(1, H - 56)
	split2:SetPoint("TOPLEFT", 214 + CENTER_W + 26, -48)

	-- Right: the display settings, edit mode, test.
	local panel = CreateFrame("Frame", nil, frame)
	panel:SetSize(196, H - 110)
	panel:SetPoint("TOPRIGHT", -18, -54)
	buildDisplay(panel)
	editButton = button(frame, ns.L.editMode, 94, 24)
	editButton:SetPoint("BOTTOMRIGHT", -120, 16)
	editButton:SetScript("OnClick", function() ns.SetEditing(not ns.Editing()) end)
	local test = button(frame, ns.L.test, 48, 24)
	test:SetPoint("BOTTOMRIGHT", -68, 16)
	test:SetScript("OnClick", function() SlashCmdList.CYCLOPBUFF("test") end)
	local reset = button(frame, ns.L.resetBtn, 48, 24)
	reset:SetPoint("BOTTOMRIGHT", -18, 16)
	reset:SetScript("OnClick", function() SlashCmdList.CYCLOPBUFF("reset") end)

	-- The icon under the cursor while a buff is dragged.
	ghost = CreateFrame("Frame", nil, UIParent)
	ghost:SetSize(SLOT, SLOT)
	ghost:SetFrameStrata("TOOLTIP")
	ghost.tex = ghost:CreateTexture(nil, "OVERLAY")
	ghost.tex:SetAllPoints()
	ghost.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	ghost:SetAlpha(0.85)
	ghost:SetScript("OnUpdate", function(self)
		local x, y = cursor()
		self:ClearAllPoints()
		self:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
	end)
	ghost:Hide()

	buildMenu()
	frame:Hide()
end

-- The category the window opens on next (a buff just silenced from the screen: where to undo it).
function ns.Options.Focus(cat)
	if frame and frame:IsShown() then return end
	current = cat
	if search then search:SetText("") end
end

function ns.Options.Toggle()
	if not frame then return end
	frame:SetShown(not frame:IsShown()) -- OnShow refreshes it
end

-- For the tests: a buff dragged from its slot and dropped onto another buff's slot, or onto a section
-- when `onto` is a mode. The cursor is said to be over the target (and the list) only. False when the
-- buff or the target is not in the window.
function ns.Options.Drop(fromEntry, onto)
	local from, target
	for _, s in ipairs(slots) do
		if s:IsShown() and s.entry == fromEntry then from = s end
		if type(onto) ~= "string" and s:IsShown() and s.entry == onto then target = s end
	end
	for _, sec in ipairs(sections) do
		if sec.mode == onto then target = sec.area end
	end
	if not from or not target then return false end
	local yes, no = function() return true end, function() return false end
	for _, s in ipairs(slots) do s.IsMouseOver = no end
	for _, sec in ipairs(sections) do sec.area.IsMouseOver = no end
	target.IsMouseOver, scroll.IsMouseOver = yes, yes
	startDrag(from)
	stopDrag()
	for _, s in ipairs(slots) do s.IsMouseOver = nil end
	for _, sec in ipairs(sections) do sec.area.IsMouseOver = nil end
	scroll.IsMouseOver = nil
	return true
end
