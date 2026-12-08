local _, PRC = ...

--------------------------------------------------------------------------------
-- Display
--
-- The board on screen: an invisible anchor, and the leaves hanging from it,
-- oldest nearest the anchor and newer ones after it. It reads drops from a
-- Board and draws them; it never decides anything about a roll.
--
-- A leaf stays with its drop for as long as the drop is on screen, and a new
-- drop is added at the far end, so nothing already on the board is disturbed
-- by one arriving. Leaves are different heights and change height as they
-- fill and fold, so the stack is re-measured whenever one of them does.
--
-- A boss can drop five items at once. Only a few leaves are open at a time
-- (the oldest still worth reading); the rest wait folded to their headings,
-- still counting down, and open as the ones ahead of them are settled.
--------------------------------------------------------------------------------

local Leaf = PRC.Leaf

local Display = {}
Display.__index = Display
PRC.Display = Display

local WHITE = "Interface\\Buttons\\WHITE8x8"

function Display.New()
    local self = setmetatable({}, Display)

    local anchor = CreateFrame("Frame", "PRCBoard", UIParent, "BackdropTemplate")
    anchor:SetSize(Leaf.WIDTH, Leaf.FOLDED_HEIGHT)
    anchor:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -240, -160)
    anchor:SetClampedToScreen(true)
    anchor:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    anchor:SetBackdropColor(0, 0, 0, 0)
    anchor:SetBackdropBorderColor(0, 0, 0, 0)
    self.anchor = anchor

    -- While unlocked the whole board is one drag handle: a cover over the
    -- leaves, so grabbing any of them moves the board rather than hovering an
    -- item.
    local mover = CreateFrame("Frame", nil, anchor, "BackdropTemplate")
    mover:SetAllPoints(anchor)
    mover:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    mover:SetBackdropColor(0.23, 0.74, 0.97, 0.10)
    mover:SetBackdropBorderColor(0.23, 0.74, 0.97, 0.8)
    mover:SetFrameLevel(anchor:GetFrameLevel() + 50)
    mover:Hide()
    self.mover = mover

    local moverText = mover:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    moverText:SetPoint("BOTTOM", mover, "TOP", 0, 4)
    moverText:SetText("Peavers Roll Call - drag to move, /prc lock when done")
    self.moverText = moverText

    self.leaves = {}     -- every leaf ever built
    self.free = {}       -- leaves with no drop
    self.byKey = {}      -- drop key -> leaf on screen
    self.order = {}      -- leaves on screen, oldest drop first

    return self
end

--- Which board to draw. The real one, or the preview the settings show.
function Display:SetBoard(board)
    if self.board == board then return end
    self.board = board
    self:ReleaseAll()
    self:Relayout(false)
end

--------------------------------------------------------------------------------
-- Settings
--------------------------------------------------------------------------------

local function SavePosition(config, frame)
    local point, _, relativePoint, x, y = frame:GetPoint()
    config.framePoint = point
    config.frameRelativePoint = relativePoint
    config.frameX = x
    config.frameY = y
    if config.Save then config:Save() end
end

function Display:SetDraggable(config, draggable)
    local anchor, mover = self.anchor, self.mover
    self.unlocked = draggable

    anchor:SetMovable(draggable)
    if not draggable then
        mover:EnableMouse(false)
        mover:RegisterForDrag()
        mover:SetScript("OnDragStart", nil)
        mover:SetScript("OnDragStop", nil)
        mover:Hide()
        return
    end

    mover:EnableMouse(true)
    mover:RegisterForDrag("LeftButton")
    mover:SetScript("OnDragStart", function() anchor:StartMoving() end)
    mover:SetScript("OnDragStop", function()
        anchor:StopMovingOrSizing()
        SavePosition(config, anchor)
    end)
    mover:Show()
end

function Display:Layout(config, unlocked)
    self.config = config
    local anchor = self.anchor

    anchor:SetScale(config.scale or 1)
    anchor:SetFrameStrata(config.frameStrata or "MEDIUM")

    local point = config.framePoint or "TOPRIGHT"
    anchor:ClearAllPoints()
    anchor:SetPoint(point, UIParent, config.frameRelativePoint or point, config.frameX or 0, config.frameY or 0)

    for _, leaf in ipairs(self.leaves) do
        leaf:Configure(config)
    end

    self:SetDraggable(config, unlocked and true or false)
    self:Relayout(false)
end

--------------------------------------------------------------------------------
-- Leaves
--------------------------------------------------------------------------------

function Display:Acquire()
    local leaf = table.remove(self.free)
    if not leaf then
        leaf = Leaf.New(self.anchor, #self.leaves + 1)
        self.leaves[#self.leaves + 1] = leaf
        leaf.onResize = function() self:Restack() end
        leaf.onFoldChanged = function() self:Crowd() end
    end
    if self.config then leaf:Configure(self.config) end
    return leaf
end

function Display:Release(key)
    local leaf = self.byKey[key]
    if not leaf then return end
    self.byKey[key] = nil

    -- A leaf pushed off the screen mid-fade still owes the board its removal.
    local owed = leaf.onFaded
    leaf:Unbind()
    self.free[#self.free + 1] = leaf
    if owed then
        self.owed = self.owed or {}
        self.owed[#self.owed + 1] = owed
    end
end

function Display:ReleaseAll()
    local keys = {}
    for key in pairs(self.byKey) do keys[#keys + 1] = key end
    for _, key in ipairs(keys) do self:Release(key) end
    self.order = {}
end

--- Bind the drops that fit to leaves and stack them. Re-entrant calls - a
--- removal triggered from inside a layout - are folded into one more pass.
---@param animate boolean|nil slide new leaves in
function Display:Relayout(animate)
    if self.laying then
        self.dirty = true
        return
    end
    self.laying = true

    repeat
        self.dirty = false
        self:LayoutPass(animate ~= false)
        local owed = self.owed
        self.owed = nil
        if owed then
            for _, done in ipairs(owed) do done() end
        end
    until not self.dirty

    self.laying = false
    self:Restack()
end

function Display:LayoutPass(animate)
    local config = self.config
    local board = self.board
    if not config then return end

    -- The board keeps its drops newest first. The newest that fit are shown,
    -- in the order they dropped.
    local active = board and board.active or {}
    local shown = math.min(config.maxCards or 5, #active)

    local keep = {}
    for i = 1, shown do keep[active[i].key] = true end
    for key in pairs(self.byKey) do
        if not keep[key] then self:Release(key) end
    end

    local order = {}
    for i = shown, 1, -1 do
        local drop = active[i]
        local leaf = self.byKey[drop.key]
        if not leaf then
            leaf = self:Acquire()
            self.byKey[drop.key] = leaf
            leaf:Bind(drop, animate)
        end
        order[#order + 1] = leaf
    end
    self.order = order

    for i = 1, #order do order[i]:Render() end
    self:Crowd()
end

--- Open the oldest few leaves that have something to show; fold the rest to
--- their headings until there is room.
function Display:Crowd()
    local config = self.config
    if not config then return end

    local limit = config.maxOpen or 2
    local open = 0
    for _, leaf in ipairs(self.order) do
        if leaf:WantsOpen() then
            open = open + 1
            leaf:SetCrowded(open > limit)
        else
            leaf:SetCrowded(false)
        end
    end
end

--- Hang each leaf below (or above) the one before it, at its height as it is
--- right now. Called every frame a leaf is changing height, so it does no more
--- than set a point per leaf.
function Display:Restack()
    local config = self.config
    if not config or self.laying then return end

    local spacing = config.cardSpacing or 12
    local up = config.growDirection == "UP"
    local order = self.order
    local offset = 0

    for i = 1, #order do
        local leaf = order[i]
        leaf:SetSlot(up and "BOTTOM" or "TOP", up and offset or -offset)
        offset = offset + leaf.height + spacing
    end

    -- The anchor is exactly as big as what hangs from it, so Edit Mode's
    -- selection box and the drag cover both fit the board. Empty, it keeps a
    -- folded leaf's worth of room so there is something to grab.
    local height = #order > 0 and (offset - spacing) or Leaf.FOLDED_HEIGHT
    self.anchor:SetSize(Leaf.WIDTH, height)
end

--------------------------------------------------------------------------------
-- From the board
--------------------------------------------------------------------------------

function Display:Refresh(drop)
    local leaf = self.byKey[drop.key]
    if leaf then leaf:Render() end
end

--- The board says this drop's time is up. Its leaf, if it has one, fades once
--- its result has been on show for the full stay; then the board is told it
--- can go.
function Display:Expire(drop, done)
    local leaf = self.byKey[drop.key]
    if leaf then
        leaf:Expire(done)
    else
        done()
    end
end

function Display:IsHeld(drop)
    local leaf = self.byKey[drop.key]
    return leaf ~= nil and leaf:IsMouseOver()
end

function Display:SetShown(shown)
    self.anchor:SetShown(shown)
end

return Display
