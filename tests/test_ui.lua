---@diagnostic disable: undefined-global, deprecated, duplicate-set-field, missing-fields
--------------------------------------------------------------------------------
-- The whole addon, loaded in TOC order against stand-in widgets, and taken
-- through what a player does: a test roll played to the end, a hover, the
-- preview, a settings change, a recall.
--
-- Nothing here can say whether a leaf looks right - only a client can. What
-- it does catch is the class of mistake that would otherwise surface as a Lua
-- error in the middle of a boss kill: a nil where a frame was expected, a
-- method the widget does not have, a callback that never fires. With the widget
-- method list from wow-api (see run.sh), every method called on a stand-in must
-- be one the real client has.
--------------------------------------------------------------------------------

local here = debug.getinfo(1, "S").source:sub(2)
local testsDir = here:match("^(.*)[/\\][^/\\]+$") or "."
local h = dofile(testsDir .. "/harness.lua")

--------------------------------------------------------------------------------
-- Which methods are real
--------------------------------------------------------------------------------

local REAL

do
    local path = os.getenv("WIDGET_METHODS")
    local file = path and io.open(path, "r")
    if file then
        REAL = {}
        for line in file:lines() do REAL[line] = true end
        file:close()
        -- BackdropTemplate is a FrameXML mixin, not part of the widget API the
        -- annotations describe; these three come from it.
        REAL.SetBackdrop = true
        REAL.SetBackdropColor = true
        REAL.SetBackdropBorderColor = true
    else
        print("  (no widget method list - run through tests/run.sh with ../wow-api present for the strict check)")
    end
end

local unknownCalls = {}

--------------------------------------------------------------------------------
-- Stand-in widgets
--------------------------------------------------------------------------------

local Widget = {}
local allFrames = {}

local function Strip(text)
    return (tostring(text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

local SPECIAL = {}

local function New(kind, parent)
    local w = setmetatable({
        _kind = kind, _parent = parent, _shown = kind ~= "Frame" and kind ~= "Button",
        _scripts = {}, _points = {}, _w = 0, _h = 0, _alpha = 1, _text = nil,
        _children = {},
    }, Widget)
    if kind == "Frame" or kind == "Button" then w._shown = true end
    allFrames[#allFrames + 1] = w
    return w
end

Widget.__index = function(self, key)
    local special = SPECIAL[key]
    if special then return special end
    if type(key) == "string" and key:sub(1, 1) == "_" then return nil end
    if REAL and not REAL[key] then
        unknownCalls[key] = true
    end
    return function() return nil end
end

function SPECIAL.CreateTexture(self) return New("Texture", self) end
function SPECIAL.CreateFontString(self) return New("FontString", self) end
function SPECIAL.CreateAnimationGroup(self)
    local group = New("AnimationGroup", self)
    group._target = self
    return group
end
function SPECIAL.CreateAnimation(self, kind)
    local anim = New(kind, self)
    self._anims = self._anims or {}
    self._anims[#self._anims + 1] = anim
    return anim
end
function SPECIAL.Play(self) self._playing = true end
function SPECIAL.Stop(self) self._playing = false end
function SPECIAL.IsPlaying(self) return self._playing == true end
function SPECIAL.SetScript(self, name, fn) self._scripts[name] = fn end
function SPECIAL.GetScript(self, name) return self._scripts[name] end
function SPECIAL.Show(self) self._shown = true end
function SPECIAL.Hide(self) self._shown = false end
function SPECIAL.SetShown(self, shown) self._shown = shown and true or false end
function SPECIAL.IsShown(self) return self._shown end
function SPECIAL.SetText(self, text) self._text = text end
function SPECIAL.GetText(self) return self._text end
function SPECIAL.GetStringWidth(self) return #Strip(self._text) * 6 end
function SPECIAL.SetPoint(self, ...) self._points[#self._points + 1] = { ... } end
function SPECIAL.ClearAllPoints(self) self._points = {} end
function SPECIAL.GetPoint(self)
    local p = self._points[1]
    if not p then return "CENTER", nil, "CENTER", 0, 0 end
    return p[1], p[2], p[3], p[4], p[5]
end
function SPECIAL.SetSize(self, w, hh) self._w, self._h = w, hh end
function SPECIAL.SetWidth(self, w) self._w = w end
function SPECIAL.SetHeight(self, hh) self._h = hh end
function SPECIAL.GetWidth(self) return self._w end
function SPECIAL.GetHeight(self) return self._h end
function SPECIAL.GetCenter() return 1500, 600 end
function SPECIAL.GetEffectiveScale() return 1 end
function SPECIAL.GetFrameLevel() return 1 end
function SPECIAL.IsMouseOver(self) return self._mouseOver == true end
function SPECIAL.SetAlpha(self, a) self._alpha = a end
function SPECIAL.GetAlpha(self) return self._alpha end
function SPECIAL.SetTexture(self, t) self._texture = t end
function SPECIAL.SetColorTexture(self, r, g, b, a) self._color = { r, g, b, a } end

-- Fire an animation group's end, as the client would once it has played.
local function Finish(group)
    group._playing = false
    local fn = group._scripts.OnFinished
    if fn then fn(group) end
end

--------------------------------------------------------------------------------
-- A stand-in client
--------------------------------------------------------------------------------

local PRC = {}
local clock = 1000
local timers = {}

_G.GetTime = function() return clock end
_G.C_Timer = { After = function(sec, fn) timers[#timers + 1] = { at = clock + sec, fn = fn } end }

-- Time passes in twentieths of a second: due timers fire, then everything in
-- motion takes a step, as a frame would.
local function Advance(seconds)
    local target = clock + seconds
    while clock < target - 1e-9 do
        local step = math.min(0.05, target - clock)
        clock = clock + step
        while true do
            local idx
            for i, t in ipairs(timers) do
                if t.at <= clock + 1e-9 and (not idx or t.at < timers[idx].at) then idx = i end
            end
            if not idx then break end
            table.remove(timers, idx).fn()
        end
        if PRC.Motion then PRC.Motion.Step(step) end
    end
end

_G.CreateFrame = function(kind, _, parent) return New(kind, parent) end
_G.UIParent = New("Frame")
_G.GameTooltip = New("GameTooltip")
local tooltipLines = {}
function SPECIAL.AddLine(self, text) if self._kind == "GameTooltip" then tooltipLines[#tooltipLines + 1] = Strip(text) end end
function SPECIAL.AddDoubleLine(self, l, r) if self._kind == "GameTooltip" then tooltipLines[#tooltipLines + 1] = Strip(l) .. " | " .. Strip(r) end end

_G.RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 1, g = 0.5, b = 0.25 } end })
_G.LOCALIZED_CLASS_NAMES_MALE = {}
_G.LOCALIZED_CLASS_NAMES_FEMALE = {}
_G.UnitName = function(unit) if unit == "player" then return "Peavers" end end
_G.UnitClass = function(unit) if unit == "player" then return "Druid", "DRUID" end end
_G.UnitExists = function(unit) return unit == "player" end
_G.IsInRaid = function() return false end
_G.GetNumGroupMembers = function() return 1 end
_G.GetItemIcon = function() return 12345 end
_G.GetLootRollItemLink = function() return nil end
_G.HandleModifiedItemClick = function() end
_G.C_AddOns = { GetAddOnMetadata = function() return "1.0.0" end }
_G.NEED, _G.GREED, _G.PASS, _G.ROLL_DISENCHANT = "Need", "Greed", "Pass", "Disenchant"
_G.LOOT_ROLL_WON = "%s won: %s"

local slash
_G.PeaversCommons = {
    Utils = {
        GetDefaultFont = function() return "Fonts\\FRIZQT__.TTF" end,
        SafeSetFont = function(fs) h.truthy(fs ~= nil, "SafeSetFont given a font string") end,
        Print = function() end,
    },
    Events = {
        RegisterEvent = function() return true end,
        Init = function(_, _, fn) fn() end,
    },
    SlashCommands = { Register = function(_, _, _, commands) slash = commands end },
    ConfigManager = {
        New = function(_, _, defaults)
            local config = {}
            for k, v in pairs(defaults) do config[k] = v end
            function config:Save() end
            function config:Initialize() end
            function config:Reset() for k, v in pairs(defaults) do self[k] = v end end
            return config
        end,
    },
    SettingsSchema = { New = function() return {} end },
    EditMode = { available = false },
    ConfigUIUtils = { BuildInfoPageWithEditMode = function() end },
    SettingsUI = { CreateRedirectPage = function() end },
    ConfigRegistry = { Register = function() end },
}

--------------------------------------------------------------------------------
-- Load in TOC order
--------------------------------------------------------------------------------

local toc = assert(io.open(h.root() .. "/PeaversRollCall.toc", "r"))
for line in toc:lines() do
    local path = line:match("^%s*([^#%s][^%s]*%.lua)%s*$")
    if path then h.load((path:gsub("\\", "/")), PRC) end
end
toc:close()

h.truthy(PRC.Core and PRC.Core.display, "the addon initialised")
h.truthy(slash and slash.test, "slash commands registered")

local display = PRC.Core.display
local board = PRC.Core.board

local Motion = PRC.Motion

local function LeafFor(suffix)
    for _, drop in ipairs(board.active) do
        if drop.key:sub(-#suffix) == suffix then return display.byKey[drop.key], drop end
    end
end

local function RowCount(leaf)
    local count = 0
    for _ in pairs(leaf.byName) do count = count + 1 end
    return count
end

local function StatusOf(leaf)
    return leaf.statusText
end

--------------------------------------------------------------------------------
print("A party roll, as the mockup plays it")
--------------------------------------------------------------------------------

-- A long stay, so a settled leaf has time to fold. The default is short and
-- has a section of its own further down.
h.equal(PRC.Config.lingerSeconds, 5, "a result stays five seconds unless told otherwise")
PRC.Config.lingerSeconds = 45

slash.test("")
Advance(0.5)
h.equal(#board.active, 1, "the first drop is on the board")
Advance(1.5)
h.equal(#board.active, 2, "and the second follows it")

local ring, ringDrop = LeafFor(":ring")
local cloak = LeafFor(":cloak")
h.truthy(ring and ring.frame:IsShown(), "the first drop has a leaf on screen")
h.equal(display.order[1], ring, "the older drop hangs nearest the anchor")
h.equal(display.order[2], cloak, "the newer one after it")
h.equal(RowCount(ring), 5, "a party's leaf has a row for everybody")
h.equal(ring.columnKey, "need,greed,pass", "three columns: Need, Greed, Pass")
h.truthy(ring.drainGroup:IsPlaying(), "the timer line is running")
h.equal(ring.clock:GetText(), "59", "the corner counts the seconds left")
h.equal(StatusOf(ring), "1 of 5 has answered", "the heading counts answers")
h.truthy(ring.height > 200, "an open leaf is its full height: " .. tostring(ring.height))

local tov = ring.byName.Tov
h.truthy(tov.num:IsShown(), "a roll is inked into its row")
h.equal(tov.num:GetText(), "41", "and settles on the number rolled")
h.near(ring.byName.Selwyn.who:GetAlpha(), 0.48, 0.01, "a player who has not answered is faint")
h.near(tov.who:GetAlpha(), 1, 0.01, "one who has is in full ink")

Advance(1)   -- 3.0: Brakka needs 87, Ilka passes
h.truthy(ring.byName.Ilka.dash:IsShown(), "a pass is a dash")
h.truthy(ring.bandOn, "the band is under the leader")
h.near(ring.motion.bandY, ring.byName.Brakka.slotY, 0.01, "who is Brakka")

Advance(3.2) -- 6.2: the ring is called at 5.6
h.truthy(ringDrop.resolvedAt ~= nil, "the drop was called")
h.truthy(ring.settled, "and the leaf has settled it")
h.equal(StatusOf(ring), "Won by Brakka, Need 87", "the heading says who won")
h.truthy(ring.byName.Brakka.ring and ring.byName.Brakka.ring:IsShown(), "the winning number is ringed")
h.near(ring.byName.Tov.frame:GetAlpha(), 0.42, 0.02, "the others fade back")
h.near(ring.byName.Brakka.frame:GetAlpha(), 1, 0.01, "the winner does not")
h.near(ring.seal:GetAlpha(), 1, 0.01, "the seal is down")
h.truthy(not ring.drainGroup:IsPlaying(), "the timer stopped")
h.equal(ring.byName.Peavers.state, "need", "without Off-spec, an off-spec roll is a Need")

Advance(1.3) -- 7.5: the cloak is called at 6.9
h.equal(StatusOf(cloak), "You won it, Greed 91", "your own win says so")

--------------------------------------------------------------------------------
print("Folding, and the pointer")
--------------------------------------------------------------------------------

Advance(3.5) -- 11.0: the ring folded at 9.8
h.truthy(ring.shut, "a settled leaf folds")
h.near(ring.height, PRC.Leaf.FOLDED_HEIGHT, 0.01, "down to its heading")
h.truthy(not ring.fold:IsShown(), "with the matrix closed")
h.near(display.order[2].slotY, -(PRC.Leaf.FOLDED_HEIGHT + 12), 0.01, "the leaf below moved up under it")

ring.frame._mouseOver = true
ring.frame._scripts.OnEnter(ring.frame)
Advance(0.7)
h.truthy(ring.height > 200, "hovering opens it again")
ring.frame._mouseOver = false
ring.frame._scripts.OnLeave(ring.frame)
Advance(0.7)
h.near(ring.height, PRC.Leaf.FOLDED_HEIGHT, 0.01, "and leaving lets it fold")

-- Held under the pointer: it does not fade.
ring.frame._mouseOver = true
ring.frame._scripts.OnEnter(ring.frame)
Advance(60)
h.truthy(display.byKey[ringDrop.key] == ring, "a hovered leaf stays past its time")
ring.frame._mouseOver = false
ring.frame._scripts.OnLeave(ring.frame)

Advance(10)
h.equal(#board.active, 0, "faded leaves leave the board")
h.equal(#board.history, 0, "sample drops are not kept for recall")
h.equal(Motion.Count(), 0, "and nothing is left moving")

--------------------------------------------------------------------------------
print("A raid roll")
--------------------------------------------------------------------------------

slash.test("raid")
Advance(4)
local raid, raidDrop = LeafFor(":raid")
h.truthy(raid.raid, "twenty players make a raid's leaf")
h.equal(raid.columnKey, "need,greed", "which has no Pass column")
h.truthy(RowCount(raid) < 10, "rows arrive as players answer")
h.truthy(raid.footText:find("passed") and raid.footText:find("yet to answer"), "the foot counts the rest: " .. raid.footText)

Advance(5.5)
h.truthy(raid.settled, "the raid roll was called")
h.equal(RowCount(raid), 10, "ten players wanted it")
h.equal(raid.footText, "10 passed", "ten did not")
h.equal(StatusOf(raid), "Won by Brakka, Need 87", "the best Need wins")
h.equal(raid.byName.Brakka.slotY, 0, "and stands at the top")

-- Best claim first: every Need above every Greed, higher rolls above lower.
local sorted = {}
for _, row in pairs(raid.byName) do sorted[#sorted + 1] = row end
table.sort(sorted, function(a, b) return a.slotY < b.slotY end)
local inOrder = true
for i = 2, #sorted do
    local a, b = sorted[i - 1].roller, sorted[i].roller
    local ra, rb = PRC.Model.RANK[a.state], PRC.Model.RANK[b.state]
    if ra > rb or (ra == rb and a.roll < b.roll) then inOrder = false end
end
h.truthy(inOrder, "the rows read best claim first")

tooltipLines = {}
raid.frame._scripts.OnEnter(raid.frame)
h.truthy(#tooltipLines >= 2, "hovering a raid's leaf lists the drop")
h.truthy(tooltipLines[1]:find("Bonereaver"), "starting with the item")
raid.frame._scripts.OnLeave(raid.frame)

--------------------------------------------------------------------------------
print("A raid on Classic, with every choice")
--------------------------------------------------------------------------------

slash.test("raid retail classic")
Advance(7.4)
local late, lateDrop = LeafFor("3:raid")
h.equal(late.columnKey, "need,offspec,transmog,greed", "Off-spec and Transmog get columns once chosen")
h.equal(late.columnWidth, 44, "which narrows them all")
local dots, numbers = 0, 0
for _, row in pairs(late.byName) do
    if row.dot:IsShown() then dots = dots + 1 end
    if row.num:IsShown() then numbers = numbers + 1 end
end
h.truthy(dots > 0 and numbers == 0, "a choice with no roll yet is a dot")
h.truthy(not late.bandOn, "and nobody leads until there are numbers")

Advance(1.05)
h.truthy(lateDrop.resolvedAt ~= nil, "the window closed")
h.truthy(not late.settled, "but the winner waits for the rolls to be inked in")
Advance(4)
h.truthy(late.settled, "then is called")
local allInked = true
for _, row in pairs(late.byName) do
    if row.dot:IsShown() or not row.num:IsShown() or row.num:GetText() ~= tostring(row.roller.roll) then
        allInked = false
    end
end
h.truthy(allInked, "every dot became its roll")
h.equal(StatusOf(late), "Won by Brakka, Need 87", "main-spec Need still wins")

slash.clear()
Advance(1)
h.equal(#board.active, 0, "clear empties the board")

--------------------------------------------------------------------------------
print("A real drop, recalled")
--------------------------------------------------------------------------------

local link = "|cffa335ee|Hitem:1::::::::80:::::|h[Ring]|h|r"
local drop = board:Add("real", link, clock, 60)
PRC.Model.SetRoller(drop, "Peavers", { state = "need", roll = 50, isSelf = true, class = "DRUID" })
PRC.Model.Resolve(drop, "Peavers", false, clock)
board:Changed(drop)
local real = display.byKey.real
h.equal(StatusOf(real), "You won it, Need 50", "a drop that arrives already called is shown called")
h.truthy(real.shut, "and folded, with no ceremony")
h.near(real.seal:GetAlpha(), 1, 0.01, "the seal already down")
h.equal(real.byName.Peavers.num:GetText(), "50", "and the roll already written")
Advance(0.6)
h.equal(Motion.Count(), 0, "nothing is left moving once it has slid in")
Advance(50)
h.equal(#board.active, 0, "it faded")
slash.recall()
h.equal(#board.active, 1, "recall brings it back")
h.truthy(display.byKey.real and display.byKey.real.frame:IsShown(), "on a leaf")
slash.clear()

--------------------------------------------------------------------------------
print("Several drops at once")
--------------------------------------------------------------------------------

PRC.Config.maxOpen = 1
slash.test("")
Advance(2.5)
ring, cloak = LeafFor(":ring"), LeafFor(":cloak")
h.truthy(not ring.shut, "the first drop is open")
h.truthy(cloak.shut, "the second waits folded while only one may be open")
h.truthy(cloak.motion.ruleA == 1, "with its timer line still showing")
Advance(8.5)
h.truthy(ring.shut, "once the first has folded")
h.truthy(not cloak.wantFold and not cloak.crowded, "the second had its turn open")
slash.clear()
PRC.Config.maxOpen = 2

--------------------------------------------------------------------------------
print("A short stay")
--------------------------------------------------------------------------------

PRC.Config.lingerSeconds = 5
local began = clock
slash.test("")
Advance(6.2) -- the ring is called at 5.6
local ringDrop2
ring, ringDrop2 = LeafFor(":ring")
h.truthy(ring.settled, "the ring is called")
Advance(4)   -- 10.2: a long stay would have folded it at 9.8
h.truthy(not ring.shut and ring.height > 200, "a result kept five seconds is never folded")
h.truthy(display.byKey[ringDrop2.key] == ring, "and is still there 4.6 seconds after the seal")
Advance(1)   -- 11.2: five seconds after the seal is 10.6, and the fade takes 0.35
h.equal(display.byKey[ringDrop2.key], nil, "then fades")
h.equal(#board.active, 1, "the cloak, called later, has a little longer")
Advance(1.5)
h.equal(#board.active, 0, "and follows it")
h.equal(Motion.Count(), 0, "with nothing left moving")
h.truthy(clock - began < 13, "the whole roll is off the screen within seconds of ending")

-- On Classic the rolls are inked in after the window closes, so the seal comes
-- down well after the board's own clock started.
slash.test("raid classic")
Advance(8.4)
local slow, slowDrop = LeafFor(":raid")
h.truthy(slowDrop.resolvedAt ~= nil and not slow.settled, "the window closed with the rolls still to ink")
local sealedAt
for _ = 1, 200 do
    Advance(0.05)
    if slow.settled then sealedAt = clock break end
end
h.truthy(sealedAt and sealedAt > slowDrop.resolvedAt + 1, "the seal came down more than a second later")
Advance(slowDrop.resolvedAt + 5.5 - clock)
h.truthy(display.byKey[slowDrop.key] == slow and slow.frame:GetAlpha() == 1,
    "the stay is counted from the seal, not from the window closing")
Advance(sealedAt + 4.8 - clock)
h.truthy(display.byKey[slowDrop.key] == slow, "all five seconds of it")
Advance(0.8)
h.equal(#board.active, 0, "then it goes")

-- A result that waited folded behind another is read from when it opens.
PRC.Config.maxOpen = 1
began = clock
slash.test("")
Advance(7.5) -- both called: the ring at 5.6, the cloak at 6.9
ring, cloak = LeafFor(":ring"), LeafFor(":cloak")
h.truthy(cloak.settled and cloak.shut, "the second drop was called while it waited folded")
Advance(4)   -- 11.5: the ring went at about 11
h.equal(#board.active, 1, "the first has faded")
h.truthy(not cloak.crowded, "which lets the second open")
Advance(1.5) -- 13.0: past five seconds from the cloak's own seal
h.truthy(not cloak.shut and cloak.height > 200 and cloak.frame:GetAlpha() == 1,
    "and it is given its five seconds open")
Advance(4)
h.equal(#board.active, 0, "before it goes too")
h.equal(Motion.Count(), 0, "with nothing left moving")
PRC.Config.maxOpen = 2

-- A recalled drop was asked for: it gets longer than the setting.
local again = board:Add("again", link, clock, 60)
PRC.Model.SetRoller(again, "Peavers", { state = "greed", roll = 12, isSelf = true, class = "DRUID" })
PRC.Model.Resolve(again, "Peavers", false, clock)
board:Changed(again)
h.truthy(not display.byKey.again.shut, "a drop that arrives called is shown open for its short stay")
Advance(6)
h.equal(#board.active, 0, "and goes after it")
slash.recall()
Advance(10)
h.equal(#board.active, 1, "a recalled drop outstays the setting")
Advance(12)
h.equal(#board.active, 0, "but not for long")

--------------------------------------------------------------------------------
print("Preview, settings, many drops")
--------------------------------------------------------------------------------

slash.unlock()
h.equal(display.board, PRC.Core.preview, "unlocking shows the preview")
h.equal(#PRC.Core.preview.active, 3, "three sample drops")
h.truthy(display.mover:IsShown(), "the drag cover is up")
h.truthy(not display.order[1].shut, "the called party drop is held open")
h.truthy(display.order[2].raid and not display.order[2].settled, "the raid drop is still rolling")
h.truthy(display.order[3].shut, "the one everybody passed on is folded")
h.equal(display.order[3].statusText, "Everyone passed", "and says so")

PRC.Config.maxCards = 2
PRC.Config.growDirection = "UP"
PRC.ApplySetting()
local shown = 0
for _ in pairs(display.byKey) do shown = shown + 1 end
h.equal(shown, 2, "only as many leaves as the setting allows")
h.equal(display.order[1].slotPoint, "BOTTOM", "stacked up from the bottom")

slash.lock()
h.equal(display.board, board, "locking goes back to the real board")
h.truthy(not display.mover:IsShown(), "the drag cover is down")

for i = 1, 12 do board:Add("bulk" .. i, link, clock, 60) end
shown = 0
for _ in pairs(display.byKey) do shown = shown + 1 end
h.equal(shown, 2, "a flood of drops still shows two leaves")

slash.clear()
h.equal(#board.active, 0, "clear empties the board")
slash.reset()
h.equal(PRC.Config.maxCards, 5, "reset restores the defaults")

--------------------------------------------------------------------------------
print("Methods")
--------------------------------------------------------------------------------

local names = {}
for name in pairs(unknownCalls) do names[#names + 1] = name end
table.sort(names)
h.equal(table.concat(names, ", "), "", "every widget method called exists in the client")

h.finish()
