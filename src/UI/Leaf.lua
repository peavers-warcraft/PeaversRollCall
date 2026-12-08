local _, PRC = ...

--------------------------------------------------------------------------------
-- Leaf
--
-- One drop, drawn as a leaf of a parchment ledger:
--
--   [icon]  Band of Accuria                                   52
--           3 of 5 have answered
--   ===========================================================  <- the timer
--                                  Need      Greed     Pass
--   | Brakka                        87
--   | Peavers  you                             62
--   | Tov                                                -
--
-- Players down the side, choices across the top. Each answer is inked into its
-- square as it lands; a gold band follows whoever is ahead; and when the roll
-- is called the winning number is ringed in red, the others fade back, and a
-- wax seal comes down where the timer was. A few seconds later the page folds
-- shut to its heading, which by then says who won.
--
-- The look is fixed by design/ledger-mockup.html. The numbers below are that
-- page's CSS, one for one - change them there first.
--
-- Nothing here runs while a leaf is at rest. Movement goes through Motion,
-- whose one frame is hidden whenever nothing is moving, and the timer line is
-- shrunk by the client's own animation system.
--------------------------------------------------------------------------------

local Model = PRC.Model
local Palette = PRC.Palette
local Motion = PRC.Motion

local EASE = Motion.EASE
local TEXTURE = Palette.TEXTURE
local INK, SEPIA, RULE, TINT = Palette.INK, Palette.SEPIA, Palette.RULE, Palette.TINT

local Leaf = {}
Leaf.__index = Leaf
PRC.Leaf = Leaf

local Row = {}
Row.__index = Row

--------------------------------------------------------------------------------
-- Measurements, from the mockup
--------------------------------------------------------------------------------

local WIDTH = 372
local PAD = 16                       -- left and right of everything
local INNER = WIDTH - PAD * 2        -- 340: the rule, the matrix
local HEAD = 64                      -- icon, item, status
local TOP = HEAD + 2                 -- ... and the timer rule: all a folded leaf is
local COLS = 30                      -- the column heads and their double rule
local FOOT = 27                      -- the counting line under a raid's rows
local FOLD_PAD = 12                  -- below the last row
local TEXT_X = PAD + 40 + 11         -- item and status, right of the icon
local TEXT_W = INNER - 40 - 11 - 38 - 11
local CORNER_X, CORNER_Y = -(PAD + 19), -33  -- centre of the clock and the seal

local CAP_ROWS = 10                  -- most rows a raid's leaf shows
local WIDE, NARROW = 58, 44          -- a choice column, up to three and beyond

local FOLD_AFTER = 4.2               -- seconds a called leaf stays open
local FOLD_ROOM = 3                  -- a fold is only worth it with this long left after it

-- The paper is one tall picture, 512 units square at two pixels a unit: a leaf
-- 372 x 464 with 24 units of shadow round it. It is drawn as a top cap, a
-- middle cropped to whatever height is needed, and a foot strip that fades in
-- over the join.
local TEX = 512
local MARGIN = 24
local CAP = 30
local PAPER_W = 432
local PAPER_U = PAPER_W / TEX
local PAPER_MAX = 464
local FOOT_H = CAP * 2 + MARGIN      -- 84 units of a 128-unit strip

Leaf.WIDTH = WIDTH
Leaf.FOLDED_HEIGHT = TOP

local QUESTION_MARK = 134400

--------------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------------

local function Solid(parent, layer, color, alpha, sublevel)
    local texture = parent:CreateTexture(nil, layer, nil, sublevel)
    texture:SetColorTexture(color[1], color[2], color[3], alpha or 1)
    return texture
end

local function Text(parent, justify, color)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    fs:SetShadowOffset(0, 0)
    color = color or INK
    fs:SetTextColor(color[1], color[2], color[3], 1)
    return fs
end

local function ItemIcon(link)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if not id then return QUESTION_MARK end
    local icon
    if C_Item and C_Item.GetItemIconByID then icon = C_Item.GetItemIconByID(id) end
    if not icon and GetItemIcon then icon = GetItemIcon(id) end
    return icon or QUESTION_MARK
end

--------------------------------------------------------------------------------
-- A row: one player
--------------------------------------------------------------------------------

function Row.New(leaf)
    local self = setmetatable({}, Row)
    self.leaf = leaf

    local frame = CreateFrame("Frame", nil, leaf.rowsFrame)
    frame:SetFrameLevel(leaf.rowsFrame:GetFrameLevel() + 2)
    frame:SetSize(INNER, 30)
    self.frame = frame

    -- The dotted rule under every row: one dot and one gap, repeated.
    local line = frame:CreateTexture(nil, "BACKGROUND")
    line:SetTexture(TEXTURE.dots, "REPEAT", "REPEAT")
    line:SetTexCoord(0, INNER / 2, 0, 1)
    line:SetVertexColor(TINT[1], TINT[2], TINT[3], 0.32)
    line:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    line:SetSize(INNER, 1)

    -- Who: the class pip and the name, which fade together while the player
    -- has not answered.
    local who = CreateFrame("Frame", nil, frame)
    who:SetAllPoints(frame)
    self.who = who

    local pipEdge = Solid(who, "ARTWORK", INK, 0.6)
    pipEdge:SetPoint("LEFT", who, "LEFT", 2, 0)
    pipEdge:SetSize(6, 15)
    self.pipEdge = pipEdge

    local pip = who:CreateTexture(nil, "ARTWORK", nil, 1)
    pip:SetPoint("TOPLEFT", pipEdge, "TOPLEFT", 1, -1)
    pip:SetPoint("BOTTOMRIGHT", pipEdge, "BOTTOMRIGHT", -1, 1)
    self.pip = pip

    self.name = Text(who, "LEFT")
    self.name:SetPoint("LEFT", who, "LEFT", 16, 0)
    self.you = Text(who, "LEFT", SEPIA)
    self.you:SetPoint("LEFT", self.name, "RIGHT", 8, -1)

    -- The marks. A player makes one choice, so a row has one of each and moves
    -- them to the column that choice belongs to.
    self.blot = frame:CreateTexture(nil, "ARTWORK", nil, -1)
    self.blot:SetTexture(TEXTURE.blot)
    self.blot:SetAlpha(0)

    self.num = Text(frame, "CENTER")
    self.num:Hide()

    self.dot = frame:CreateTexture(nil, "ARTWORK")
    self.dot:SetTexture(TEXTURE.dot)
    self.dot:SetVertexColor(INK[1], INK[2], INK[3], 1)
    self.dot:Hide()

    self.dash = Solid(frame, "ARTWORK", SEPIA, 1)
    self.dash:SetSize(16, 2)
    self.dash:Hide()

    -- A number lands a little large and settles: 1.55 down past 1 and back. A
    -- font string cannot be resized by hand each frame without redrawing its
    -- glyphs, so this one movement is left to the client's animation system.
    local landing = self.num:CreateAnimationGroup()
    local down = landing:CreateAnimation("Scale")
    local back = landing:CreateAnimation("Scale")
    if down.SetScaleFrom then
        down:SetOrder(1)
        down:SetDuration(0.27)
        down:SetScaleFrom(1.55, 1.55)
        down:SetScaleTo(0.967, 0.967)
        down:SetSmoothing("OUT")
        down:SetOrigin("CENTER", 0, 0)
        back:SetOrder(2)
        back:SetDuration(0.15)
        back:SetScaleFrom(0.967, 0.967)
        back:SetScaleTo(1, 1)
        back:SetSmoothing("IN_OUT")
        back:SetOrigin("CENTER", 0, 0)
    end
    self.landing = landing

    return self
end

function Row:Bind(roller, raid)
    Motion.Reset(self)
    self.landing:Stop()

    self.roller = roller
    self.raid = raid
    self.state = nil
    self.roll = nil
    self.class = nil
    self.fitKey = nil
    self.x = 0
    self.y = 0
    self.slotY = 0

    self.height = raid and 24 or 30
    self.nameSize = raid and 15 or 17
    self.numSize = raid and 17 or 20

    self.frame:SetHeight(self.height)
    self.pipEdge:SetSize(6, raid and 12 or 15)
    Palette.Write(self.name, "text", self.nameSize, roller.short or roller.name)
    Palette.Write(self.you, "italic", 13, roller.isSelf and "you" or "")

    self:ClearMarks()
    if self.ring then self.ring:Hide() end
    if self.sweepClip then self.sweepClip:Hide() end

    self.who:SetAlpha(1)
    self.frame:SetAlpha(1)
    self.frame:Show()
end

function Row:Release()
    Motion.Reset(self)
    self.landing:Stop()
    self.roller = nil
    self.frame:Hide()
end

function Row:ClearMarks()
    Motion.Cancel(self, "reveal")
    Motion.Cancel(self, "spin")
    Motion.Cancel(self, "numAlpha")
    Motion.Cancel(self, "dot")
    Motion.Cancel(self, "dash")
    self.landing:Stop()
    self.num:Hide()
    self.dot:Hide()
    self.dash:Hide()
end

function Row:Place()
    self.frame:ClearAllPoints()
    self.frame:SetPoint("TOPLEFT", self.leaf.rowsFrame, "TOPLEFT", self.x, -self.y)
end

--- Move to a slot, gliding there unless this is the first time or `instant`.
function Row:SetSlot(y, instant)
    self.slotY = y
    Motion.To(self, "y", y, instant and 0 or 0.5, EASE.glide, function(value)
        self.y = value
        self:Place()
    end)
end

--- A raid's row arrives when its player answers: in from the left.
function Row:Enter()
    Motion.Run(self, "enter", 0.4, EASE.glide, function(p)
        self.x = -12 * (1 - p)
        self.frame:SetAlpha(p)
        self:Place()
    end)
end

--- Faded back once somebody else has won.
function Row:SetLost(lost, instant)
    -- An arriving row is fading in; let it finish rather than fight it.
    if self.motion and self.motion.alpha == nil and not lost then
        self.motion.alpha = 1
        self.motionGoal.alpha = 1
        return
    end
    Motion.To(self, "alpha", lost and 0.42 or 1, instant and 0 or 0.45, EASE.out, function(value)
        self.frame:SetAlpha(value)
    end)
end

-- Keep the name inside its column, and leave room for "you".
function Row:FitName(nameColumn)
    local roller = self.roller
    local key = nameColumn .. ":" .. tostring(roller.short)
    if self.fitKey == key then return end
    self.fitKey = key

    local room = nameColumn - 16 - 6
    if roller.isSelf then room = room - self.you:GetStringWidth() - 8 end

    self.name:SetWidth(0)
    if self.name:GetStringWidth() > room then
        self.name:SetWidth(math.max(20, room))
    end
end

-- The ink spreading under a mark as it lands.
function Row:Blot()
    local blot = self.blot
    Motion.Run(self, "blot", 0.62, EASE.out, function(p)
        local size = 32 * (0.3 + 1.2 * p)
        blot:SetSize(size, size)
        blot:SetAlpha(0.9 * (1 - p))
    end)
end

function Row:InkNumber(roll, instant)
    local num = self.num
    num:Show()

    if instant then
        Palette.Write(num, "text", self.numSize, roll)
        num:SetAlpha(1)
        return
    end

    self:Blot()
    num:SetAlpha(0)
    Motion.Run(self, "numAlpha", 0.19, EASE.linear, function(p) num:SetAlpha(p) end)
    self.landing:Stop()
    self.landing:Play()

    -- The number tumbles for a moment before it settles on the roll.
    local shown = 0
    Palette.Write(num, "text", self.numSize, math.random(99))
    Motion.Run(self, "spin", 0.315, EASE.linear, function(p)
        local step = math.floor(p * 7)
        if step ~= shown then
            shown = step
            Palette.Write(num, "text", self.numSize, p >= 1 and roll or math.random(99))
        end
    end)
end

-- A choice whose roll the game has not told us yet.
function Row:InkDot(instant)
    local dot = self.dot
    dot:Show()

    if instant then
        dot:SetSize(16, 16)
        dot:SetAlpha(1)
        return
    end

    self:Blot()
    Motion.Run(self, "dot", 0.36, EASE.ink, function(p)
        local size = 16 * (1.55 - 0.55 * p)
        dot:SetSize(size, size)
        dot:SetAlpha(math.min(1, p))
    end)
end

-- A pass: a short stroke drawn left to right.
function Row:InkDash(instant)
    local dash = self.dash
    dash:Show()

    if instant then
        dash:SetWidth(16)
        dash:SetAlpha(1)
        return
    end

    Motion.Run(self, "dash", 0.3, EASE.out, function(p)
        dash:SetWidth(math.max(0.01, 16 * p))
        dash:SetAlpha(p)
    end)
end

-- A soft light crossing the row as its player answers.
function Row:Sweep()
    local clip = self.sweepClip
    if not clip then
        clip = CreateFrame("Frame", nil, self.frame)
        clip:SetAllPoints(self.frame)
        clip:SetClipsChildren(true)
        self.sweepClip = clip

        self.sweep = clip:CreateTexture(nil, "OVERLAY")
        self.sweep:SetTexture(TEXTURE.sweep)
    end

    local sweep = self.sweep
    sweep:SetSize(INNER, self.height)
    clip:Show()

    Motion.Run(self, "sweep", 0.7, EASE.out, function(p)
        sweep:ClearAllPoints()
        sweep:SetPoint("LEFT", clip, "LEFT", INNER * (2 * p - 1), 0)
    end, function()
        clip:Hide()
    end)
end

--- Ring the mark in red. With `stamp` it comes down from large, turning; without
--- it is simply there.
function Row:ShowRing(stamp)
    local ring = self.ring
    if not ring then
        ring = self.frame:CreateTexture(nil, "OVERLAY")
        ring:SetTexture(TEXTURE.ring)
        self.ring = ring
    end

    local size = self.raid and 57 or 64
    ring:ClearAllPoints()
    ring:SetPoint("CENTER", self.frame, "LEFT", self.markX or 0, 0)
    ring:Show()

    if not stamp then
        Motion.Cancel(self, "ring")
        ring:SetSize(size, size)
        ring:SetRotation(0)
        ring:SetAlpha(1)
        return
    end

    ring:SetAlpha(0)
    Motion.Run(self, "ring", 0.34, EASE.stamp, function(p)
        local scale = 1.7 - 0.7 * p
        ring:SetSize(size * scale, size * scale)
        ring:SetRotation(math.rad(10 * (1 - p)))
        ring:SetAlpha(math.max(0, math.min(1, p)))
    end, nil, 0.1)
end

function Row:HideRing()
    Motion.Cancel(self, "ring")
    if self.ring then self.ring:Hide() end
end

--- Bring the row in line with its player's answer.
---@param sheet table Model.Sheet
---@param columnWidth number
---@param instant boolean no ceremony: the answer was already there
function Row:Update(sheet, columnWidth, instant)
    local roller = self.roller
    local state, roll = roller.state, roller.roll

    if roller.class ~= self.class then
        self.class = roller.class
        local r, g, b = Palette.Class(roller.class)
        self.pip:SetColorTexture(r, g, b, 1)
    end

    local nameColumn = INNER - #sheet.columns * columnWidth
    self:FitName(nameColumn)

    -- Where this player's column is. It can move: a new column appears the
    -- first time anybody picks Off-spec or Transmog.
    local column = sheet.columnOf[state]
    if column then
        local x = nameColumn + (column - 0.5) * columnWidth
        if x ~= self.markX then
            self.markX = x
            for _, mark in ipairs({ self.num, self.dot, self.blot }) do
                mark:ClearAllPoints()
                mark:SetPoint("CENTER", self.frame, "LEFT", x, 0)
            end
            self.dash:ClearAllPoints()
            self.dash:SetPoint("LEFT", self.frame, "LEFT", x - 8, 0)
            if self.ring then
                self.ring:ClearAllPoints()
                self.ring:SetPoint("CENTER", self.frame, "LEFT", x, 0)
            end
        end
    end

    if state ~= self.state then
        self.state = state
        self.roll = roll
        self:ClearMarks()

        local answered = column ~= nil
        Motion.To(self, "who", answered and 1 or 0.48, instant and 0 or 0.4, EASE.out, function(value)
            self.who:SetAlpha(value)
        end)

        if answered then
            if state == "pass" then
                self:InkDash(instant)
            elseif roll then
                self:InkNumber(roll, instant)
            else
                self:InkDot(instant)
            end
            if not instant then self:Sweep() end
        end
    elseif Model.IS_CLAIM[state] and roll ~= self.roll then
        -- The roll for a choice already on the page. On Classic every roll
        -- arrives at once when the window closes, so they are inked in one
        -- after another rather than all in the same instant.
        self.roll = roll
        if roll then
            if instant then
                self.dot:Hide()
                self:InkNumber(roll, true)
            else
                Motion.After(self, "reveal", self.leaf:Stagger(), function()
                    Motion.Cancel(self, "dot")
                    self.dot:Hide()
                    self:InkNumber(roll, false)
                end)
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Construction
--------------------------------------------------------------------------------

function Leaf.New(parent, index)
    local self = setmetatable({}, Leaf)
    self.anchor = parent

    local frame = CreateFrame("Frame", "PRCLeaf" .. index, parent)
    frame:SetSize(WIDTH, TOP)
    frame:Hide()
    self.frame = frame

    -- Paper.
    local paperTop = frame:CreateTexture(nil, "BACKGROUND")
    paperTop:SetTexture(TEXTURE.paper)
    paperTop:SetPoint("TOPLEFT", frame, "TOPLEFT", -MARGIN, MARGIN)
    paperTop:SetSize(PAPER_W, MARGIN + CAP)
    paperTop:SetTexCoord(0, PAPER_U, 0, (MARGIN + CAP) / TEX)

    local paperMid = frame:CreateTexture(nil, "BACKGROUND")
    paperMid:SetTexture(TEXTURE.paper)
    paperMid:SetPoint("TOPLEFT", frame, "TOPLEFT", -MARGIN, -CAP)
    paperMid:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", PAPER_W - MARGIN, CAP)
    self.paperMid = paperMid

    local paperFoot = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    paperFoot:SetTexture(TEXTURE.foot)
    paperFoot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", -MARGIN, -MARGIN)
    paperFoot:SetSize(PAPER_W, FOOT_H)
    paperFoot:SetTexCoord(0, PAPER_U, 0, FOOT_H / 128)

    -- The icon is its own button: hovering it shows the item, a modified click
    -- links it to chat, as every item button in the game does.
    local iconButton = CreateFrame("Button", nil, frame)
    iconButton:SetSize(40, 40)
    iconButton:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -13)
    iconButton:RegisterForClicks("LeftButtonUp")
    self.iconButton = iconButton

    local glint = iconButton:CreateTexture(nil, "BACKGROUND")
    glint:SetColorTexture(1, 0.96, 0.84, 0.5)
    glint:SetPoint("TOPLEFT", iconButton, "BOTTOMLEFT", 0, 0)
    glint:SetPoint("TOPRIGHT", iconButton, "BOTTOMRIGHT", 0, 0)
    glint:SetHeight(1)

    self.iconEdge = iconButton:CreateTexture(nil, "BORDER")
    self.iconEdge:SetAllPoints(iconButton)

    local well = iconButton:CreateTexture(nil, "ARTWORK")
    well:SetColorTexture(0.086, 0.075, 0.102, 1)
    well:SetPoint("TOPLEFT", iconButton, "TOPLEFT", 2, -2)
    well:SetPoint("BOTTOMRIGHT", iconButton, "BOTTOMRIGHT", -2, 2)

    local icon = iconButton:CreateTexture(nil, "ARTWORK", nil, 1)
    icon:SetPoint("TOPLEFT", iconButton, "TOPLEFT", 2, -2)
    icon:SetPoint("BOTTOMRIGHT", iconButton, "BOTTOMRIGHT", -2, 2)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    self.icon = icon

    -- Item and status.
    self.item = Text(frame, "LEFT")
    self.item:SetPoint("TOPLEFT", frame, "TOPLEFT", TEXT_X, -14)
    self.item:SetWidth(TEXT_W)

    -- Two lines in a window one line tall: when the status changes the old one
    -- leaves upwards as the new one rises into place.
    local statusClip = CreateFrame("Frame", nil, frame)
    statusClip:SetPoint("TOPLEFT", frame, "TOPLEFT", TEXT_X, -35)
    statusClip:SetSize(TEXT_W, 21)
    statusClip:SetClipsChildren(true)
    self.statusClip = statusClip
    self.statusLines = { Text(statusClip, "LEFT", SEPIA), Text(statusClip, "LEFT", SEPIA) }
    self.statusOwners = { {}, {} }
    self.statusIndex = 1

    -- The corner: seconds left, then the seal.
    self.clock = Text(frame, "CENTER", SEPIA)
    self.clock:SetPoint("CENTER", frame, "TOPRIGHT", CORNER_X, CORNER_Y)

    self.seal = frame:CreateTexture(nil, "OVERLAY")
    self.seal:SetTexture(TEXTURE.seal)
    self.seal:SetPoint("CENTER", frame, "TOPRIGHT", CORNER_X, CORNER_Y)
    self.seal:SetSize(64, 64)
    self.seal:SetAlpha(0)

    -- The rule under the heading, and the ink line that runs down along it
    -- with the roll timer.
    self.rule = Solid(frame, "ARTWORK", TINT, 0.2)
    self.rule:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -HEAD)
    self.rule:SetSize(INNER, 2)

    local drain = Solid(frame, "ARTWORK", INK, 1, 1)
    drain:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -HEAD)
    drain:SetSize(INNER, 2)
    drain:Hide()
    self.drain = drain

    local drainGroup = drain:CreateAnimationGroup()
    local drainScale = drainGroup:CreateAnimation("Scale")
    if drainScale.SetOrigin then drainScale:SetOrigin("LEFT", 0, 0) end
    drainGroup:SetScript("OnFinished", function() drain:Hide() end)
    self.drainGroup = drainGroup
    self.drainScale = drainScale

    -- Everything below the heading lives in a window that closes when the
    -- leaf folds.
    local fold = CreateFrame("Frame", nil, frame)
    fold:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -TOP)
    fold:SetSize(WIDTH, 1)
    fold:SetClipsChildren(true)
    self.fold = fold

    for _, y in ipairs({ COLS - 3, COLS - 1 }) do
        local line = Solid(fold, "ARTWORK", RULE, 1)
        line:SetPoint("TOPLEFT", fold, "TOPLEFT", PAD, -y)
        line:SetSize(INNER, 1)
    end

    local rowsFrame = CreateFrame("Frame", nil, fold)
    rowsFrame:SetPoint("TOPLEFT", fold, "TOPLEFT", PAD, -COLS)
    rowsFrame:SetSize(INNER, 1)
    self.rowsFrame = rowsFrame

    -- The gold band under whoever is ahead. One band, moved between rows.
    local band = rowsFrame:CreateTexture(nil, "ARTWORK")
    band:SetTexture(TEXTURE.band)
    band:SetSize(INNER + 20, 30)
    band:SetPoint("TOPLEFT", rowsFrame, "TOPLEFT", -10, 0)
    band:SetAlpha(0)
    self.band = band

    local bandClip = CreateFrame("Frame", nil, rowsFrame)
    bandClip:SetAllPoints(band)
    bandClip:SetFrameLevel(rowsFrame:GetFrameLevel() + 1)
    bandClip:SetClipsChildren(true)
    self.bandClip = bandClip

    self.shine = bandClip:CreateTexture(nil, "ARTWORK")
    self.shine:SetTexture(TEXTURE.shine)
    self.shine:Hide()

    self.foot = Text(fold, "LEFT", SEPIA)
    self.foot:SetPoint("TOPLEFT", rowsFrame, "BOTTOMLEFT", 0, -9)

    self.heads = {}
    self.tints = {}
    self.rows = {}       -- every row ever built
    self.freeRows = {}
    self.byName = {}     -- roller name -> row on the page

    self.height = TOP
    self.foldP = 1
    self.rowsH = 0
    self.footH = 0
    self.dx, self.dy = 0, 0
    self.slotPoint, self.slotY = "TOP", 0

    local function Hover() self:HoverChanged() end

    frame:SetScript("OnEnter", function()
        Hover()
        -- A party's page already says everything. A raid's leaves out who
        -- passed and who has not answered; the tooltip names them.
        if self.drop and self.raid and PRC.Tooltip then PRC.Tooltip:Show(self) end
    end)
    frame:SetScript("OnLeave", function()
        Hover()
        if GameTooltip then GameTooltip:Hide() end
    end)

    iconButton:SetScript("OnEnter", function(button)
        Hover()
        local link = self.drop and self.drop.link
        if not link or not GameTooltip then return end
        GameTooltip:SetOwner(button, "ANCHOR_LEFT")
        GameTooltip:SetHyperlink(link)
        GameTooltip:Show()
    end)
    iconButton:SetScript("OnLeave", function()
        Hover()
        if GameTooltip then GameTooltip:Hide() end
    end)
    iconButton:SetScript("OnClick", function()
        local link = self.drop and self.drop.link
        if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
    end)

    return self
end

function Leaf:Configure(config)
    self.config = config
    local interactive = config.showTooltip ~= false
    self.frame:EnableMouse(interactive)
    self.iconButton:EnableMouse(interactive)
end

--------------------------------------------------------------------------------
-- Where it sits
--------------------------------------------------------------------------------

function Leaf:Place()
    self.frame:ClearAllPoints()
    self.frame:SetPoint(self.slotPoint, self.anchor, self.slotPoint, self.dx, self.slotY + self.dy)
end

--- The display's word on where this leaf hangs from the board's anchor.
function Leaf:SetSlot(point, y)
    self.slotPoint, self.slotY = point, y
    self:Place()
end

-- The fold, the rows and the foot decide the height; the paper follows.
function Leaf:Resize()
    local body = COLS + self.rowsH + self.footH + FOLD_PAD
    local foldHeight = body * self.foldP

    if foldHeight < 0.5 then
        self.fold:Hide()
    else
        self.fold:SetHeight(foldHeight)
        self.fold:Show()
    end

    local height = TOP + foldHeight
    if height == self.height then return end
    self.height = height

    self.frame:SetHeight(height)
    self.paperMid:SetTexCoord(0, PAPER_U, (MARGIN + CAP) / TEX,
        (MARGIN + math.min(height, PAPER_MAX) - CAP) / TEX)

    if self.onResize then self.onResize() end
end

--------------------------------------------------------------------------------
-- Folding
--------------------------------------------------------------------------------

-- A leaf is shut when its roll is done with (wantFold) or when the board has
-- more open leaves than it shows at once (crowded) - unless the pointer is on
-- it, which always opens it.
function Leaf:ApplyFold(instant)
    local shut = (self.wantFold or self.crowded) and not self.hover
    self.shut = shut

    Motion.To(self, "fold", shut and 0 or 1, instant and 0 or 0.55, EASE.glide, function(value)
        self.foldP = value
        self:Resize()
    end)

    -- A finished leaf folds to its heading alone. One still rolling keeps its
    -- timer line, so a folded leaf can still be seen running down.
    local showRule = not (shut and self.settled)
    Motion.To(self, "ruleA", showRule and 1 or 0, instant and 0 or 0.4, EASE.out, function(value)
        self.rule:SetAlpha(value)
    end)
end

function Leaf:SetWantFold(want, instant)
    if self.wantFold == want then return end
    self.wantFold = want
    self:ApplyFold(instant)
    if self.onFoldChanged then self.onFoldChanged() end
end

--- Whether this leaf would be open if there were room for it.
function Leaf:WantsOpen()
    return self.drop ~= nil and not self.wantFold
end

function Leaf:SetCrowded(crowded)
    if self.crowded == crowded then return end
    self.crowded = crowded
    -- A result that waited its turn folded is read from when it opens.
    if self.settled then self.readSince = not crowded and GetTime() or nil end
    self:ApplyFold(self.boundAt == GetTime())
end

--- How long this leaf's result stays, in seconds.
function Leaf:Linger()
    local drop, config = self.drop, self.config
    return (drop and drop.lingerFor) or (config and config.lingerSeconds) or 5
end

-- A result kept only a few seconds is spent open; folding it would leave
-- nothing but the fold to watch.
function Leaf:Folds()
    local config = self.config
    if config and config.foldSettled == false then return false end
    return self:Linger() >= FOLD_AFTER + FOLD_ROOM
end

function Leaf:HoverChanged()
    local over = self.frame:IsShown() and self.frame:IsMouseOver() or false
    if over == self.hover then return end
    self.hover = over
    self:ApplyFold(false)
end

--------------------------------------------------------------------------------
-- Heading
--------------------------------------------------------------------------------

function Leaf:RenderHead(drop)
    local r, g, b = Palette.Quality(drop.itemColor)
    self.iconEdge:SetColorTexture(r, g, b, 1)
    self.icon:SetTexture(ItemIcon(drop.link))

    r, g, b = Palette.QualityInk(drop.itemColor)
    self.item:SetTextColor(r, g, b, 1)
    Palette.Write(self.item, "caps", 19, drop.itemName or "")
end

--- Change the line under the item. The old line leaves upwards, the new one
--- rises into its place.
function Leaf:SetStatus(text, instant)
    if text == self.statusText then return end
    self.statusText = text

    local lines, owners, clip = self.statusLines, self.statusOwners, self.statusClip
    local old = lines[self.statusIndex]
    local oldOwner = owners[self.statusIndex]
    self.statusIndex = self.statusIndex == 1 and 2 or 1
    local new = lines[self.statusIndex]
    local newOwner = owners[self.statusIndex]

    local color = self.settled and INK or SEPIA
    new:SetTextColor(color[1], color[2], color[3], 1)
    Palette.Write(new, "italic", 15, text)
    new:Show()

    local function At(line, y, alpha)
        line:ClearAllPoints()
        line:SetPoint("LEFT", clip, "LEFT", 0, y)
        line:SetAlpha(alpha)
    end

    if instant then
        Motion.Stop(oldOwner)
        Motion.Stop(newOwner)
        old:Hide()
        At(new, 0, 1)
        return
    end

    Motion.Run(oldOwner, "leave", 0.26, EASE.into, function(p) At(old, 8 * p, 1 - p) end, function() old:Hide() end)
    At(new, -8, 0)
    Motion.Run(newOwner, "arrive", 0.36, EASE.glide, function(p) At(new, -8 * (1 - p), p) end)
end

--------------------------------------------------------------------------------
-- The timer
--------------------------------------------------------------------------------

function Leaf:StartDrain(drop)
    self.drainGroup:Stop()
    self.drain:Hide()

    if drop.resolvedAt or not drop.duration or not self.drainScale.SetScaleFrom then return end

    local remaining = (drop.startedAt + drop.duration) - GetTime()
    if remaining <= 0.2 then return end

    local fraction = math.min(1, remaining / drop.duration)
    self.drainScale:SetScaleFrom(fraction, 1)
    self.drainScale:SetScaleTo(0.001, 1)
    self.drainScale:SetDuration(remaining)
    self.drain:Show()
    self.drainGroup:Play()
end

-- The seconds left, in the corner. One timer a second while the roll is open;
-- it stops itself when the drop is called or the leaf is given another drop.
function Leaf:StartClock(drop)
    self.clockToken = (self.clockToken or 0) + 1
    local token = self.clockToken

    local function Tick()
        if self.clockToken ~= token or self.drop ~= drop or drop.resolvedAt then return end

        local left = drop.duration and (drop.startedAt + drop.duration - GetTime()) or 0
        if left <= 0 then
            Palette.Write(self.clock, "text", 17, "")
            return
        end

        Palette.Write(self.clock, "text", 17, math.ceil(left - 0.001))

        -- Wake as the number is due to change, not a second from whenever the
        -- drop happened to be drawn.
        local wait = left - math.floor(left)
        if wait < 0.05 then wait = wait + 1 end
        C_Timer.After(wait, Tick)
    end

    Tick()
end

--------------------------------------------------------------------------------
-- The matrix
--------------------------------------------------------------------------------

function Leaf:RenderColumns(sheet)
    local columns = sheet.columns
    local count = #columns
    local width = count > 3 and NARROW or WIDE
    self.columnWidth = width

    local key = table.concat(columns, ",")
    if key == self.columnKey then return end
    self.columnKey = key

    local fold, rowsFrame = self.fold, self.rowsFrame
    local nameColumn = INNER - count * width

    for i = 1, count do
        local head = self.heads[i]
        if not head then
            head = Text(fold, "CENTER", SEPIA)
            self.heads[i] = head
        end
        head:ClearAllPoints()
        head:SetPoint("CENTER", fold, "TOPLEFT", PAD + nameColumn + (i - 0.5) * width, -16)
        Palette.Write(head, "italic", 14, Palette.HEAD[columns[i]] or "")
        head:Show()

        -- Every other column carries a faint wash from its head to the last
        -- row, so the eye can run down it.
        local tint = self.tints[i]
        if i % 2 == 1 then
            if not tint then
                tint = Solid(fold, "BACKGROUND", TINT, 0.055)
                self.tints[i] = tint
            end
            tint:ClearAllPoints()
            tint:SetPoint("TOPLEFT", fold, "TOPLEFT", PAD + nameColumn + (i - 1) * width, 0)
            tint:SetPoint("BOTTOMRIGHT", rowsFrame, "BOTTOMLEFT", nameColumn + i * width, 0)
            tint:Show()
        elseif tint then
            tint:Hide()
        end
    end

    -- Heads are built for every column, tints for every other one, so the
    -- heads are the list without holes to count along.
    for i = count + 1, #self.heads do
        if self.heads[i] then self.heads[i]:Hide() end
        if self.tints[i] then self.tints[i]:Hide() end
    end
end

function Leaf:AcquireRow()
    local row = table.remove(self.freeRows)
    if not row then
        row = Row.New(self)
        self.rows[#self.rows + 1] = row
    end
    return row
end

function Leaf:ReleaseRows()
    for name, row in pairs(self.byName) do
        row:Release()
        self.freeRows[#self.freeRows + 1] = row
        self.byName[name] = nil
    end
end

--- When to ink the next of several rolls that arrived together: 0.12 seconds
--- after the one before. Also notes when the last of them will have landed,
--- so the winner is not called over numbers still appearing.
function Leaf:Stagger()
    local now = GetTime()
    local at = math.max(now, (self.revealAt or -1) + 0.12)
    self.revealAt = at
    self.busyUntil = at + 0.45
    return at - now
end

function Leaf:RenderRows(sheet, instant)
    -- A sixth player turns a party's page into a raid's: different rows, in a
    -- different order. Start it again rather than morph it.
    if self.raid ~= sheet.raid then
        self:ReleaseRows()
        self.raid = sheet.raid
    end

    local raid = sheet.raid
    local rowHeight = raid and 24 or 30
    local shown = sheet.rows
    local byName = self.byName

    local keep = {}
    for i = 1, #shown do
        local roller = shown[i]
        keep[roller.name] = true

        local row = byName[roller.name]
        local fresh = row == nil
        if fresh then
            row = self:AcquireRow()
            byName[roller.name] = row
            row:Bind(roller, raid)
        end

        row:SetSlot((i - 1) * rowHeight, instant or fresh)
        if fresh and raid and not instant then row:Enter() end
        row:Update(sheet, self.columnWidth, instant)
    end

    for name, row in pairs(byName) do
        if not keep[name] then
            row:Release()
            self.freeRows[#self.freeRows + 1] = row
            byName[name] = nil
        end
    end

    Motion.To(self, "rowsH", #shown * rowHeight, instant and 0 or 0.5, EASE.glide, function(value)
        self.rowsH = value
        self.rowsFrame:SetHeight(math.max(1, value))
        self:Resize()
    end)
end

-- The band sits under the leader while the roll is open and under the winner
-- once it is called, when it also brightens and a light runs along it.
function Leaf:RenderBand(target, won, instant)
    local band = self.band
    local row = target and self.byName[target.name]

    if not row then
        self.bandOn = false
        Motion.To(self, "bandA", 0, instant and 0 or 0.35, EASE.out, function(value) band:SetAlpha(value) end)
        return
    end

    local function At(y)
        band:ClearAllPoints()
        band:SetPoint("TOPLEFT", self.rowsFrame, "TOPLEFT", -10, -y)
    end

    band:SetSize(INNER + 20, row.height)
    -- Its first appearance is where the leader is, not a glide down from the
    -- top of the page.
    Motion.To(self, "bandY", row.slotY, (instant or not self.bandOn) and 0 or 0.5, EASE.glide, At)
    self.bandOn = true

    local color = won and Palette.LEAF_WON or Palette.LEAF
    band:SetVertexColor(color[1], color[2], color[3], 1)

    if won and not self.bandWon then
        self.bandWon = true
        Motion.To(self, "bandA", 0.5, 0, nil, function(value) band:SetAlpha(value) end)

        if not instant then
            local shine, clip, width = self.shine, self.bandClip, INNER + 20
            shine:SetSize(width, row.height)
            shine:ClearAllPoints()
            shine:SetPoint("LEFT", clip, "LEFT", -width, 0)
            shine:Show()
            Motion.Run(self, "shine", 0.9, EASE.out, function(p)
                shine:ClearAllPoints()
                shine:SetPoint("LEFT", clip, "LEFT", width * (2 * p - 1), 0)
            end, function()
                shine:Hide()
            end, 0.15)
        end
    else
        Motion.To(self, "bandA", won and 0.5 or 0.2, instant and 0 or 0.35, EASE.out,
            function(value) band:SetAlpha(value) end)
    end
end

--------------------------------------------------------------------------------
-- Calling it
--------------------------------------------------------------------------------

-- The seal comes down where the clock was: large and turned, a touch too far,
-- then home. The leaf gives a little under it.
function Leaf:StampSeal()
    local seal = self.seal
    local stamp = EASE.stamp

    seal:SetAlpha(0)
    Motion.Run(self, "seal", 0.36, EASE.linear, function(p)
        local scale, turn, alpha
        if p < 0.6 then
            local e = stamp(p / 0.6)
            scale = 1.9 + (0.94 - 1.9) * e
            turn = 14 - 16 * e
            alpha = math.max(0, math.min(1, e))
        else
            local e = stamp((p - 0.6) / 0.4)
            scale = 0.94 + 0.06 * e
            turn = -2 + 2 * e
            alpha = 1
        end
        seal:SetSize(64 * scale, 64 * scale)
        seal:SetRotation(math.rad(turn))
        seal:SetAlpha(alpha)
    end, nil, 0.08)

    Motion.Run(self, "thud", 0.24, EASE.linear, function(p)
        local down = p < 0.4 and EASE.out(p / 0.4) or 1 - EASE.out((p - 0.4) / 0.6)
        self.dy = -2 * down
        self:Place()
    end, nil, 0.16)
end

--- The drop has been called. Once per drop.
function Leaf:Settle(instant)
    local drop = self.drop
    self.settled = true
    self.readSince = not self.crowded and GetTime() or nil

    self.drainGroup:Stop()
    local fade = instant and 0 or 0.4
    Motion.To(self, "drainA", 0, fade, EASE.out, function(value) self.drain:SetAlpha(value) end)
    Motion.To(self, "clockA", 0, instant and 0 or 0.25, EASE.out, function(value) self.clock:SetAlpha(value) end)

    if Model.Winner(drop) then
        if instant then
            self.seal:SetSize(64, 64)
            self.seal:SetRotation(0)
            self.seal:SetAlpha(1)
        else
            self:StampSeal()
        end
    end

    if drop.keepOpen or not self:Folds() then return end

    if instant then
        self:SetWantFold(true, true)
    else
        Motion.After(self, "foldTimer", FOLD_AFTER, function() self:SetWantFold(true) end)
    end
end

-- Everything that depends on whether the drop is called: who is faded, where
-- the band is, the ring, and the words.
function Leaf:RenderResult(drop, sheet, instant)
    local settled = self.settled
    local winner = settled and Model.Winner(drop) or nil

    for _, row in pairs(self.byName) do
        row:SetLost(settled and row.roller ~= winner, instant)
    end

    local target = winner
    if not settled then
        local leader = Model.Leader(drop)
        if leader and leader.roll then target = leader end
    end
    self:RenderBand(target, winner ~= nil, instant)

    local winnerRow = winner and self.byName[winner.name]
    if winnerRow ~= self.ringRow then
        if self.ringRow then self.ringRow:HideRing() end
        self.ringRow = winnerRow
        if winnerRow then winnerRow:ShowRing(not instant) end
    end

    -- The line under the item.
    local status
    if settled then
        if winner then
            status = winner.isSelf and "You won it" or ("Won by " .. (winner.short or winner.name))
            if Model.IS_CLAIM[winner.state] then status = status .. ", " .. Palette.Verdict(winner) end
        elseif drop.allPassed then
            status = "Everyone passed"
        else
            status = "No result"
        end
    elseif sheet.total == 0 then
        status = "Rolling"
    elseif sheet.waiting > 0 then
        local answered = sheet.total - sheet.waiting
        status = answered .. " of " .. sheet.total .. (answered == 1 and " has answered" or " have answered")
    else
        status = "Everyone has answered"
    end
    self:SetStatus(status, instant)

    -- A raid's page leaves most of the raid out; the foot counts them.
    local foot = ""
    if sheet.raid then
        local parts = {}
        if sheet.more > 0 then parts[#parts + 1] = sheet.more .. " more rolled" end
        if sheet.passed > 0 then parts[#parts + 1] = sheet.passed .. " passed" end
        if sheet.waiting > 0 then
            parts[#parts + 1] = sheet.waiting .. (settled and " didn't answer" or " yet to answer")
        end
        foot = table.concat(parts, ", ")
    end
    if foot ~= self.footText then
        self.footText = foot
        Palette.Write(self.foot, "italic", 14, foot)
        self.footH = foot ~= "" and FOOT or 0
        self:Resize()
    end
end

--------------------------------------------------------------------------------
-- Binding and drawing
--------------------------------------------------------------------------------

--- Show this drop on this leaf. A leaf keeps its drop for as long as the drop
--- is on screen.
---@param animate boolean slide in from the right
function Leaf:Bind(drop, animate)
    Motion.Reset(self)
    for _, owner in ipairs(self.statusOwners) do Motion.Stop(owner) end
    self:ReleaseRows()

    self.drop = drop
    self.boundAt = GetTime()
    self.renderedVersion = nil
    self.timingFor = nil
    self.columnKey = nil
    self.raid = nil

    self.settled = false
    self.readSince = nil
    self.wantFold = false
    self.crowded = false
    self.hover = false
    self.shut = false
    self.bandOn = false
    self.bandWon = false
    self.ringRow = nil
    self.revealAt = nil
    self.busyUntil = nil
    self.statusText = nil
    self.footText = nil
    self.onFaded = nil

    self.foldP = 1
    self.rowsH = 0
    self.footH = 0
    self.dx, self.dy = 0, 0

    self.statusLines[1]:Hide()
    self.statusLines[2]:Hide()
    self.shine:Hide()
    self.seal:SetAlpha(0)
    self.band:SetAlpha(0)
    self.drain:SetAlpha(1)
    self.clock:SetAlpha(1)
    self.rule:SetAlpha(1)
    Palette.Write(self.clock, "text", 17, "")
    Palette.Write(self.foot, "italic", 14, "")

    -- Placed, not moved to: these are where each value starts.
    local function Nothing() end
    Motion.To(self, "fold", 1, 0, nil, Nothing)
    Motion.To(self, "ruleA", 1, 0, nil, Nothing)
    Motion.To(self, "rowsH", 0, 0, nil, Nothing)
    Motion.To(self, "bandA", 0, 0, nil, Nothing)
    Motion.To(self, "drainA", 1, 0, nil, Nothing)
    Motion.To(self, "clockA", 1, 0, nil, Nothing)

    self:RenderHead(drop)
    self.height = nil
    self:Resize()

    self.frame:SetAlpha(1)
    self.frame:Show()
    self:Place()

    if animate then
        self.dx = 28
        self.frame:SetAlpha(0)
        self:Place()
        Motion.Run(self, "arrive", 0.46, EASE.enter, function(p)
            self.dx = 28 * (1 - p)
            self.frame:SetAlpha(math.min(1, p))
            self:Place()
        end)
    end
end

function Leaf:Unbind()
    Motion.Reset(self)
    for _, owner in ipairs(self.statusOwners) do Motion.Stop(owner) end
    self:ReleaseRows()

    self.drop = nil
    self.clockToken = (self.clockToken or 0) + 1
    self.onFaded = nil
    self.drainGroup:Stop()
    self.drain:Hide()
    self.frame:Hide()
end

function Leaf:Render()
    local drop = self.drop
    if not drop then return end
    if self.renderedVersion == drop.version then return end
    self.renderedVersion = drop.version

    -- Whatever a drop already holds when it is first shown - a recalled drop,
    -- the preview, a history the game hands over whole - is simply there. Only
    -- what happens afterwards is played out.
    local instant = self.boundAt == GetTime()
    local sheet = Model.Sheet(drop, CAP_ROWS)

    self:RenderColumns(sheet)
    self:RenderRows(sheet, instant)

    -- The countdown restarts only when the window itself changes, not on every
    -- answer that comes in.
    local timing = tostring(drop.startedAt) .. ":" .. tostring(drop.duration) .. ":" .. tostring(drop.resolvedAt)
    if self.timingFor ~= timing then
        self.timingFor = timing
        self:StartDrain(drop)
        self:StartClock(drop)
    end

    if drop.resolvedAt and not self.settled then
        -- Rolls still being inked in: call it once the last has landed.
        local wait = (self.busyUntil or 0) - GetTime()
        if instant or wait <= 0 then
            Motion.Cancel(self, "settle")
            self:Settle(instant)
        else
            Motion.After(self, "settle", wait + 0.25, function()
                if self.drop ~= drop or self.settled then return end
                self:Settle(false)
                self:RenderResult(drop, Model.Sheet(drop, CAP_ROWS), false)
            end)
        end
    end

    self:RenderResult(drop, sheet, instant)
end

--- The board says this drop's time is up. The board counts from when the roll
--- was called; what the player sees is the seal coming down, which is later
--- when the rolls are inked in one by one, and later still for a leaf that
--- waited folded behind others. So the stay is measured again from here, and
--- the leaf fades only once it has been readable for all of it.
function Leaf:Expire(done)
    self.onFaded = done

    local function Look()
        if not self.readSince then
            Motion.After(self, "expire", 0.25, Look)
            return
        end
        local left = self.readSince + self:Linger() - GetTime()
        if left > 0.02 then
            Motion.After(self, "expire", left, Look)
        elseif self:IsMouseOver() then
            Motion.After(self, "expire", 1, Look)
        else
            self:FadeOut(done)
        end
    end
    Look()
end

--- Fade out, then call `done`.
function Leaf:FadeOut(done)
    if not self.frame:IsShown() then
        if done then done() end
        return
    end

    self.onFaded = done
    Motion.Run(self, "leave", 0.35, EASE.out, function(p)
        self.frame:SetAlpha(1 - p)
    end, function()
        self.frame:Hide()
        local owed = self.onFaded
        self.onFaded = nil
        if owed then owed() end
    end)
end

function Leaf:IsMouseOver()
    return self.frame:IsShown() and self.frame:IsMouseOver()
end

return Leaf
