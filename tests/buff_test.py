"""Buff out of the game: its Lua runs in a real Lua 5.1 (lupa) against a stand-in of the WoW API.

    python tests/buff_test.py
"""
import os
import unittest

from lupa import lua51

ADDON = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
FILES = ("Data.lua", "Locales.lua", "Core.lua", "Display.lua", "Options.lua")

API = r"""
W = { locale = "frFR", printed = {}, frames = {}, buffs = {}, now = 1000, class = "PRIEST", level = 60, version = VERSION,
      spells = { [1243] = "Mot de pouvoir : Robustesse", [19705] = "Bien nourri", [17626] = "Flacon des Titans" } }
local Wd = W
function GetLocale() return Wd.locale end
function GetTime() return Wd.now end
function UnitClass() return "Prêtre", Wd.class end
function UnitLevel() return Wd.level end
function GetMaxPlayerLevel() return 60 end
C_AddOns = { GetAddOnMetadata = function(addon, key) if key == "Version" then return Wd.version end end }
function print(s) Wd.printed[#Wd.printed + 1] = s end
strlower, strtrim = string.lower, function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
C_Spell = { GetSpellName = function(id) return Wd.spells[id] end, GetSpellTexture = function(id) return id end }
C_UnitAuras = { GetAuraDataByIndex = function(unit, i)
  local b = Wd.buffs[i]
  if b then return { name = b.name, icon = b.icon, spellId = b.id, duration = b.duration or 0,
                     expirationTime = b.expires or 0, applications = b.count or 0 } end
end }
local function frame(name)
  local f = { scripts = {}, shown = true }
  setmetatable(f, { __index = function(t, k)
    if not k:match("^%u") then return nil end -- fields (self.entry...) are not methods
    return function(self, ...)
      if k == "SetScript" then local what, fn = ...; self.scripts[what] = fn
      elseif k == "Show" or k == "Hide" or k == "SetShown" then
        local on = (k == "Show") or (k == "SetShown" and (...) and true) or false
        local was = self.shown
        self.shown = on
        -- Like the game: OnShow / OnHide run when it changes.
        if on ~= was and self.scripts[on and "OnShow" or "OnHide"] then self.scripts[on and "OnShow" or "OnHide"](self) end
      elseif k == "IsShown" or k == "IsVisible" then return self.shown
      elseif k == "SetText" then self.text = (...)
      elseif k == "GetText" then return rawget(self, "text")
      elseif k == "SetChecked" then self.checked = (...)
      elseif k == "GetChecked" then return rawget(self, "checked")
      elseif k == "SetTexture" then self.texture = (...)
      elseif k == "SetDesaturated" then self.desaturated = (...)
      elseif k == "GetWidth" or k == "GetHeight" then return 300
      elseif k == "GetPoint" then return "CENTER", nil, "CENTER", 10, 20
      elseif k == "GetFont" then return "font", 12
      elseif k == "CreateFontString" or k == "CreateTexture" then return frame()
      end
    end
  end })
  if name then _G[name] = f end
  Wd.frames[#Wd.frames + 1] = f
  return f
end
function CreateFrame(kind, name) return frame(name) end
UIParent = frame()
GameTooltip = frame()
SlashCmdList = {}
function fire(event, ...)
  for _, f in ipairs(Wd.frames) do
    if f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
  end
end
function slash(text) SlashCmdList.CYCLOPBUFF(text) end
function buff(i, t) Wd.buffs[i] = t end
"""


def version():
    with open(os.path.join(ADDON, "Buff.toc"), encoding="utf-8") as f:
        for line in f:
            if line.startswith("## Version:"):
                return line.split(":", 1)[1].strip()


def load(before=None):
    lua = lua51.LuaRuntime(unpack_returned_tuples=True)
    lua.execute('VERSION = "%s"' % version())
    lua.execute(API)
    if before:
        lua.execute(before)
    ns = lua.table()
    for name in FILES:
        with open(os.path.join(ADDON, name), encoding="utf-8") as f:
            chunk = lua.eval("function(src, name) return assert(loadstring(src, name)) end")(f.read(), name)
        chunk("Buff", ns)
    lua.globals().fire("PLAYER_LOGIN")
    return lua, ns


class Buff(unittest.TestCase):
    def setUp(self):
        self.lua, self.ns = load()
        self.g = self.lua.globals()

    def shown(self, mode="icon"):
        return [s.entry.key for s in self.ns.Shown(mode).values() if not s.missing]

    def keys(self, cat, mode):
        return [e.key for e in self.ns.Entries(cat, mode).values()]

    def test_data_is_well_formed(self):
        cats = {c.key for c in self.ns.CATEGORIES.values()}
        keys = set()
        for e in self.ns.BUFFS.values():
            self.assertIn(e.cat, cats, e.key)
            self.assertNotIn(e.key, keys)
            keys.add(e.key)
            self.assertGreater(len(e.ids), 0, e.key)
        for c in cats - {"seen"}:
            self.assertGreater(len(self.ns.Entries(c)), 0, c)

    def test_nothing_shown_without_buffs(self):
        # A new install shows its missing ones greyed; with that option off, nothing at all.
        self.assertTrue(self.g.CyclopBuffDisplay.shown)
        self.g.CyclopBuffDB.icons.missing = False
        self.ns.Refresh()
        self.assertFalse(self.g.CyclopBuffDisplay.shown)

    def test_buffs_by_id_name_and_icon(self):
        self.lua.execute('buff(1, { name = "Mot de pouvoir : Robustesse", icon = 135987, id = 10938, duration = 1800, expires = 2800 })')
        self.lua.execute('buff(2, { name = "Bien nourri", icon = 136000 })')  # by its French name, no ID
        self.lua.execute('buff(3, { name = "Food XP", icon = 133943 })')  # Forever XP food, by its icon
        self.g.fire("UNIT_AURA", "player")
        self.assertEqual(self.shown(), ["fortitude", "well_fed"])
        self.assertTrue(self.g.CyclopBuffDisplay.shown)

    def test_ranks_are_one_buff_the_longest(self):
        self.lua.execute('buff(1, { name = "X", id = 1243, duration = 1800, expires = 1100 })')
        self.lua.execute('buff(2, { name = "X", id = 10938, duration = 1800, expires = 2500 })')
        shown = [s for s in self.ns.Shown("icon").values() if not s.missing]
        self.assertEqual(len(shown), 1)
        self.assertEqual(shown[0].expires, 2500)

    def test_untick_hides_it(self):
        self.lua.execute('buff(1, { name = "Flacon des Titans", id = 17626, duration = 7200, expires = 8000 })')
        self.assertEqual(self.shown(), ["flask_titans"])
        self.ns.SetEnabled(self.ns.byKey.flask_titans, False)
        self.assertEqual(self.shown(), [])
        self.assertEqual(self.g.CyclopBuffDB.track.flask_titans, "none")

    def test_unknown_buffs_are_kept_and_off(self):
        self.lua.execute('buff(1, { name = "Bénédiction bizarre", icon = 42, id = 999001 })')
        self.assertEqual(self.shown(), [])
        self.assertEqual(self.g.CyclopBuffDB.seen["id:999001"].name, "Bénédiction bizarre")
        e = self.ns.byKey["id:999001"]
        self.assertEqual(e.cat, "seen")
        self.ns.SetEnabled(e, True)
        self.assertEqual(self.shown(), ["id:999001"])
        # Kept for the next session, still ticked (here from a 1.0.0 save, `on`).
        lua2, ns2 = load('CyclopBuffDB = { seen = { ["id:999001"] = { name = "Bénédiction bizarre", icon = 42, id = 999001 } },'
                         ' on = { ["id:999001"] = true } }')
        self.assertEqual(ns2.byKey["id:999001"].cat, "seen")
        lua2.execute('buff(1, { name = "Bénédiction bizarre", icon = 42, id = 999001 })')
        self.assertEqual([s.entry.key for s in ns2.Shown("icon").values()], ["id:999001"])

    def test_missing_greyed_after_the_ones_on(self):
        # A save from before 1.1.2 (missing turned on by hand): every buff that can be missing, one per slot.
        self.lua, self.ns = load('CyclopBuffDB = { icons = { missing = true } }')
        self.g = self.lua.globals()
        self.lua.execute('buff(1, { name = "Bien nourri", id = 19705 })')
        shown = list(self.ns.Shown("icon").values())
        self.assertEqual(shown[0].entry.key, "well_fed")
        self.assertFalse(shown[0].missing)
        missing = [s.entry.key for s in shown if s.missing]
        self.assertIn("fortitude", missing)
        self.assertIn("flask_titans", missing)
        self.assertNotIn("well_fed", missing)
        self.assertNotIn("inner_fire", missing)  # self buffs are never "missing"
        self.ns.SetAlerts(self.ns.byKey.fortitude, False)
        self.assertNotIn("fortitude", [s.entry.key for s in self.ns.Shown("icon").values() if s.missing])
        # The bars viewer has its own option, off.
        self.ns.Move(self.ns.byKey.kings, "bar")
        self.assertEqual(self.shown("bar"), [])

    def test_secret_auras_never_raise_nor_flash_missing(self):
        self.lua.execute('function issecretvalue(v) return type(v) == "table" and v.__secret == true end')
        self.g.CyclopBuffDB.icons.missing = True
        self.lua.execute('buff(1, { name = { __secret = true }, id = { __secret = true } })')
        self.g.fire("UNIT_AURA", "player")
        self.assertEqual(self.shown(), [])

    def test_order_follows_the_categories(self):
        self.lua.execute('buff(1, { name = "a", id = 17626 })')  # flask
        self.lua.execute('buff(2, { name = "b", id = 588 })')  # self
        self.lua.execute('buff(3, { name = "c", id = 1243 })')  # group
        self.assertEqual(self.shown(), ["inner_fire", "fortitude", "flask_titans"])

    def test_edit_mode_place_and_test(self):
        self.g.CyclopBuffDB.icons.missing = False
        self.assertTrue(self.g.CyclopBuffDB.locked)
        self.g.slash("edit")
        self.assertFalse(self.g.CyclopBuffDB.locked)
        # Both viewers show stand-ins, to be placed, though no buff is on.
        self.assertTrue(self.g.CyclopBuffDisplay.shown)
        self.assertTrue(self.g.CyclopBuffBars.shown)
        self.g.CyclopBuffDisplay.scripts.OnDragStop(self.g.CyclopBuffDisplay)
        self.g.CyclopBuffBars.scripts.OnDragStop(self.g.CyclopBuffBars)
        self.assertEqual(self.g.CyclopBuffDB.pos[3], 10)
        self.assertEqual(self.g.CyclopBuffDB.barPos[3], 10)
        self.g.slash("reset")
        self.assertIsNone(self.g.CyclopBuffDB.pos)
        self.assertIsNone(self.g.CyclopBuffDB.barPos)
        self.g.slash("edit")
        self.assertTrue(self.g.CyclopBuffDB.locked)
        self.assertFalse(self.g.CyclopBuffBars.shown)
        self.g.slash("unlock")  # 1.0.0's words still work
        self.assertFalse(self.g.CyclopBuffDB.locked)
        self.g.slash("lock")
        self.g.slash("test")
        self.assertTrue(self.g.CyclopBuffDisplay.shown)
        self.assertGreaterEqual(self.ns.Display.Count("icon"), 9)
        self.ns.Display.ticker.scripts.OnUpdate(self.ns.Display.ticker, 1)
        self.g.slash("test")
        self.assertFalse(self.g.CyclopBuffDisplay.shown)

    def test_bars_viewer(self):
        self.ns.Move(self.ns.byKey.flask_titans, "bar")
        self.lua.execute('buff(1, { name = "a", id = 17626, duration = 7200, expires = 4600 })')
        self.lua.execute('buff(2, { name = "b", id = 1243, duration = 1800, expires = 2000 })')
        self.g.fire("UNIT_AURA", "player")
        self.assertEqual(self.shown("bar"), ["flask_titans"])
        self.assertEqual(self.shown("icon"), ["fortitude"])
        self.assertTrue(self.g.CyclopBuffBars.shown)
        self.g.CyclopBuffDB.bars.up = True
        self.g.CyclopBuffDB.bars.icon = False
        self.ns.Refresh()
        self.ns.Display.ticker.scripts.OnUpdate(self.ns.Display.ticker, 1)

    def test_order_inside_a_category(self):
        self.assertEqual(self.keys("group", "icon")[:3], ["fortitude", "prayer_fortitude", "divine_spirit"])
        kings, fort = self.ns.byKey.kings, self.ns.byKey.fortitude
        self.ns.Move(kings, "icon", fort)  # Kings dragged before Fortitude
        self.assertEqual(self.keys("group", "icon")[:2], ["kings", "fortitude"])
        self.ns.Move(fort, "icon")  # Fortitude dragged to the end of its section
        self.assertEqual(self.keys("group", "icon")[-1], "fortitude")
        self.lua.execute('buff(1, { name = "a", id = 1243 })')
        self.lua.execute('buff(2, { name = "b", id = 20217 })')
        self.assertEqual(self.shown(), ["kings", "fortitude"])
        # The order is kept by key in the saved variables.
        self.assertEqual(self.g.CyclopBuffDB.order.kings, 1)

    def test_upgrade_from_1_0_0(self):
        lua, ns = load('CyclopBuffDB = { off = { fortitude = true }, size = 72, missing = true, locked = false,'
                       ' pos = { "CENTER", "CENTER", 5, 6 }, notMissing = { kings = true } }')
        db = lua.globals().CyclopBuffDB
        self.assertEqual(ns.Track(ns.byKey.fortitude), "none")
        self.assertEqual(ns.Track(ns.byKey.kings), "icon")
        self.assertEqual(db.icons.size, 72)
        self.assertTrue(db.icons.missing)
        self.assertFalse(db.bars.missing)
        self.assertIsNone(db.off)
        self.assertIsNone(db.size)
        self.assertFalse(db.locked)
        self.assertEqual(db.pos[3], 5)
        self.assertFalse(ns.Alerts(ns.byKey.kings))

    def test_options_window(self):
        self.g.slash("")
        self.assertTrue(self.g.CyclopBuffOptions.shown)
        # Drag Kings from "tracked buffs" to "not displayed", then back before Fortitude.
        kings, fort = self.ns.byKey.kings, self.ns.byKey.fortitude
        self.assertTrue(self.ns.Options.Drop(kings, "none"))
        self.assertEqual(self.ns.Track(kings), "none")
        self.assertTrue(self.ns.Options.Drop(kings, fort))
        self.assertEqual(self.keys("group", "icon")[:2], ["kings", "fortitude"])
        # Onto the bars section, then onto a buff not displayed: not displayed.
        self.assertTrue(self.ns.Options.Drop(kings, "bar"))
        self.assertEqual(self.ns.Track(kings), "bar")
        self.ns.Move(self.ns.byKey.salvation, "none")
        self.assertTrue(self.ns.Options.Drop(kings, self.ns.byKey.salvation))
        self.assertEqual(self.ns.Track(kings), "none")
        # Dropped back on itself: nothing moves.
        before = self.keys("group", "icon")
        self.assertTrue(self.ns.Options.Drop(fort, fort))
        self.assertEqual(self.keys("group", "icon"), before)
        # "Track none" then "Track all": each lands last, no rank kept from the other mode.
        self.ns.Move(fort, "icon", self.ns.byKey.prayer_fortitude)
        self.ns.MoveAll(self.lua.table(fort), "bar")
        self.ns.Move(self.ns.byKey.might, "bar")
        self.ns.MoveAll(self.lua.table(self.ns.byKey.wisdom), "bar")
        self.assertEqual(self.keys("group", "bar")[-1], "wisdom")
        # Searching goes through every category.
        self.g.CyclopBuffSearch.text = "titans"
        self.ns.Options.Refresh()
        self.assertTrue(self.ns.Options.Drop(self.ns.byKey.flask_titans, "bar"))
        self.assertEqual(self.ns.Track(self.ns.byKey.flask_titans), "bar")
        self.g.CyclopBuffSearch.text = ""
        self.g.CyclopBuffSearch.scripts.OnTextChanged(self.g.CyclopBuffSearch)
        self.g.slash("")
        self.assertFalse(self.g.CyclopBuffOptions.shown)

    def test_ui_every_category_and_setting(self):
        # Every tab, every section's "all"/"none", every stepper and flip, through the window's own buttons.
        clicked = 0
        self.g.slash("")
        for f in list(self.g.W.frames.values()):
            on_click = f.scripts["OnClick"] if f.scripts else None
            if on_click and f.shown and f is not self.g.CyclopBuffOptions:
                on_click(f, "LeftButton")
                clicked += 1
        self.assertGreater(clicked, 30)
        db = self.g.CyclopBuffDB
        self.assertTrue(24 <= db.icons.size <= 128)
        self.assertTrue(10 <= db.bars.alpha <= 100)

    def test_time_format(self):
        f = self.ns.Display.Format
        self.assertEqual(f(7200), "2h")
        self.assertEqual(f(1500), "25m")
        self.assertEqual(f(185), "3:05")
        self.assertEqual(f(42.4), "42")

    def missing(self, ns=None):
        return [s.entry.key for s in (ns or self.ns).Shown("icon").values() if s.missing]

    def test_first_login_says_how_to_start(self):
        said = [p for p in self.g.W.printed.values() if "/buff" in p]
        self.assertEqual(len(said), 1, list(self.g.W.printed.values()))
        self.assertEqual(self.g.CyclopBuffDB.welcomed, version())
        # The next login, same version: quiet. A new version: once more.
        lua, ns = load('CyclopBuffDB = { welcomed = VERSION }')
        self.assertEqual(len(lua.globals().W.printed), 0)
        lua, ns = load('CyclopBuffDB = { welcomed = "1.0.0" }')
        self.assertEqual(len([p for p in lua.globals().W.printed.values() if "/buff" in p]), 1)
        lua, ns = load('W.locale = "enUS"')
        self.assertIn("/buff", lua.globals().W.printed[1])

    def test_new_install_shows_what_this_class_misses(self):
        # A level 60 priest, fresh install: missing on, his own buff, food, his flask; nobody else's.
        self.assertTrue(self.g.CyclopBuffDB.icons.missing)
        self.assertEqual(sorted(self.missing()), ["flask_wisdom", "fortitude", "well_fed"])
        # Prayer of Fortitude covers Fortitude, Grilled Squid covers Well Fed.
        self.lua.execute('buff(1, { name = "p", id = 21564 })')
        self.lua.execute('buff(2, { name = "s", id = 18192 })')
        self.assertEqual(self.missing(), ["flask_wisdom"])
        # A level 20 mage: Arcane Intellect, food, the rested bonus; no flask yet.
        lua, ns = load('W.class = "MAGE"; W.level = 20')
        self.assertEqual(sorted(self.missing(ns)), ["arcane_intellect", "well_fed", "well_rested"])
        # One buff of another class, ticked by hand in the window, is shown too.
        ns.SetAlerts(ns.byKey.fortitude, True)
        self.assertIn("fortitude", self.missing(ns))

    def test_existing_users_keep_their_settings(self):
        lua, ns = load('CyclopBuffDB = { icons = { missing = false }, track = {} }')
        self.assertFalse(lua.globals().CyclopBuffDB.icons.missing)
        lua, ns = load('CyclopBuffDB = { icons = { missing = true } }')
        self.assertTrue(ns.Alerts(ns.byKey.mark_wild))  # a priest who had them all keeps them all

    def test_right_click_silence_says_how_to_undo(self):
        self.g.fire("UNIT_AURA", "player")
        item = None
        for f in self.g.W.frames.values():
            d = f.data
            if d and d.missing and d.entry.key == "flask_wisdom" and f.scripts["OnMouseUp"]:
                item = f
        self.assertIsNotNone(item)
        before = len(self.g.W.printed)
        item.scripts.OnMouseUp(item, "RightButton")
        flask = self.ns.byKey.flask_wisdom
        self.assertFalse(self.ns.Alerts(flask))
        said = self.g.W.printed[before + 1]
        self.assertIn("Flask of Distilled Wisdom", said)
        self.assertIn("/buff", said)
        self.assertIn(self.ns.L.alerts, said)
        # /buff opens on its category (the flasks, not the default group tab), its menu's tick brings it back.
        self.g.slash("")
        self.assertTrue(self.ns.Options.Drop(flask, "icon"))
        self.ns.SetAlerts(flask, True)
        self.assertIn("flask_wisdom", self.missing())

    def test_english(self):
        lua, ns = load('W.locale = "enUS"')
        self.assertEqual(ns.CategoryName(ns.CATEGORIES[3]), "Group buffs")

    def test_all_11_locales_complete_and_format_safe(self):
        import re
        spec = lambda s: re.findall(r"%[sd]", s.replace("%%", ""))
        en = self.ns.T.enUS
        self.assertEqual(len(list(self.ns.T.keys())), 11)
        for loc, tbl in self.ns.T.items():
            self.assertEqual(sorted(tbl.keys()), sorted(en.keys()), loc)
            for k, v in en.items():
                self.assertEqual(spec(tbl[k]), spec(v), (loc, k))
                self.assertTrue(tbl[k].strip(), (loc, k))
        lua, ns = load('W.locale = "deDE"')
        self.assertEqual(ns.CategoryName(ns.CATEGORIES[3]), "Gruppenbuffs")

    def test_combat_aura_error_never_raises_and_recovers_after_combat(self):
        self.g.CyclopBuffDB.icons.missing = True
        self.lua.execute("""
          real_aura = C_UnitAuras.GetAuraDataByIndex
          C_UnitAuras.GetAuraDataByIndex = function() error("Auras cannot be accessed when secret") end
        """)
        self.g.fire("UNIT_AURA", "player")
        self.assertEqual(self.shown(), [])
        self.assertEqual(self.missing(), [])
        self.lua.execute('C_UnitAuras.GetAuraDataByIndex = real_aura')
        self.lua.execute('buff(1, { name = "Mot de pouvoir : Robustesse", id = 1243 })')
        self.g.fire("PLAYER_REGEN_ENABLED")
        self.assertEqual(self.shown(), ["fortitude"])

    def test_expiring_sound_and_bar_stacks(self):
        self.lua.execute('W.sounds = 0; function PlaySound() W.sounds = W.sounds + 1 end')
        self.ns.Move(self.ns.byKey.fortitude, "bar")
        self.lua.execute('buff(1, { name = "Mot de pouvoir : Robustesse", id = 1243, duration = 60, expires = 1005, count = 3 })')
        self.g.slash("sound")
        self.assertTrue(self.g.CyclopBuffDB.sound)
        self.g.fire("UNIT_AURA", "player")
        self.assertEqual(self.g.W.sounds, 1)
        # Same expiration does not spam on ticks.
        self.ns.Display.ticker.scripts.OnUpdate(self.ns.Display.ticker, 1)
        self.assertEqual(self.g.W.sounds, 1)
        # Bar displays stack count.
        bar_names = [f.text for f in self.g.W.frames.values() if f.text and "(x3)" in str(f.text)]
        self.assertTrue(bar_names)

    def test_toc_compartment_and_author_without_taint(self):
        lua, ns = load("""
          AddonCompartmentFrame = setmetatable({}, { __index = function(_, k) error("taint:" .. k) end })
        """)
        with open(os.path.join(ADDON, "Buff.toc"), encoding="utf-8") as f:
            toc = dict(l[3:].strip().split(": ", 1) for l in f if l.startswith("## ") and ": " in l)
        self.assertEqual(toc["Author"], "Ludus")
        g = lua.globals()
        click = g[toc["AddonCompartmentFunc"]]
        enter = g[toc["AddonCompartmentFuncOnEnter"]]
        leave = g[toc["AddonCompartmentFuncOnLeave"]]
        self.assertTrue(click and enter and leave)
        self.assertFalse(g.CyclopBuffOptions.shown)
        click("Buff", "LeftButton")
        self.assertTrue(g.CyclopBuffOptions.shown)
        click("Buff", "RightButton")
        self.assertFalse(g.CyclopBuffDB.locked)
        enter("Buff", g.UIParent)
        self.assertTrue(g.GameTooltip.shown)
        leave("Buff", g.UIParent)
        self.assertFalse(g.GameTooltip.shown)


if __name__ == "__main__":
    unittest.main()
