local _, PRC = ...

--------------------------------------------------------------------------------
-- Edit Mode
--
-- One frame, one schema: the settings are where the board is. While Edit Mode
-- is open the board shows three sample drops - a party win held open, a raid
-- still rolling, and one everybody passed on, folded - so every setting can be
-- judged on the thing it changes rather than on an empty box.
--------------------------------------------------------------------------------

local PeaversCommons = _G.PeaversCommons

local EditMode = {}
PRC.EditMode = EditMode

function PRC.ApplySetting()
    if PRC.Core and PRC.Core.ApplyConfig then
        PRC.Core:ApplyConfig()
    end
end

-- Only the first group is drawn in the Edit Mode dialog itself; each of the
-- others is a button there that opens a panel beside it. So the first group
-- is what somebody selecting the board is most likely after, and it is kept
-- short: the dialog does not scroll. The dialog also has no plain number
-- field, so the X and Y offsets have to live in a panel.
EditMode.SECTIONS = {
    { key = "board", label = "Board" },
    { key = "drops", label = "Drops" },
    { key = "position", label = "Position" },
    { key = "when", label = "When To Show" },
}

EditMode.ENTRIES = {
    ----------------------------------------------------------------- board ---
    {
        key = "scale", label = "Scale", kind = "slider", section = "board",
        min = 0.6, max = 1.6, step = 0.05, unit = "percent", default = 1,
        desc = "The ledger is drawn at one size; this is how to make it bigger or smaller.",
    },
    {
        key = "lingerSeconds", label = "Seconds A Result Stays", kind = "slider", section = "board",
        min = 2, max = 60, step = 1, default = 5,
        desc = "Seconds a drop stays once its winner is sealed, before it fades. "
            .. "Hovering it holds it for as long as you are reading.",
    },
    {
        key = "growDirection", label = "Stack Drops", kind = "dropdown", section = "board",
        default = "DOWN",
        desc = "The oldest drop sits at the anchor; newer ones are added after it.",
        values = {
            { value = "DOWN", label = "Downwards, newer below" },
            { value = "UP", label = "Upwards, newer above" },
        },
    },

    ----------------------------------------------------------------- drops ---
    {
        key = "maxCards", label = "Drops On Screen", kind = "slider", section = "drops",
        min = 1, max = 10, step = 1, default = 5,
        desc = "Older drops make way for newer ones beyond this many.",
    },
    {
        key = "maxOpen", label = "Open At Once", kind = "slider", section = "drops",
        min = 1, max = 6, step = 1, default = 2,
        desc = "When a boss drops several items, this many are open in full. The "
            .. "rest wait folded to their headings, still counting down, and open "
            .. "as the ones ahead of them are settled.",
    },
    {
        key = "foldSettled", label = "Fold A Settled Drop", kind = "checkbox",
        section = "drops", default = true,
        desc = "A few seconds after the winner is sealed the drop folds to its "
            .. "heading, which says who won. Hover it to open it again. Only when "
            .. "a result stays 8 seconds or longer; a shorter stay is spent open.",
    },
    {
        key = "cardSpacing", label = "Gap Between Drops", kind = "slider", section = "drops",
        min = 0, max = 24, step = 1, unit = "px", default = 12,
    },
    {
        key = "showTooltip", label = "Respond To The Pointer", kind = "checkbox",
        section = "drops", default = true,
        desc = "Hover a folded drop to open it, a raid's drop for who passed, "
            .. "and an icon for the item. Turn off to let clicks pass through "
            .. "the board.",
    },

    -------------------------------------------------------------- position ---
    {
        key = "framePoint", label = "Anchor", kind = "dropdown", section = "position",
        fallback = "TOPRIGHT",
        desc = "Which corner the board is pinned by. Use a top corner when drops "
            .. "stack downwards, a bottom one when they stack upwards.",
        values = {
            { value = "TOPRIGHT", label = "Top right" },
            { value = "TOPLEFT", label = "Top left" },
            { value = "TOP", label = "Top" },
            { value = "CENTER", label = "Centre" },
            { value = "BOTTOM", label = "Bottom" },
            { value = "BOTTOMLEFT", label = "Bottom left" },
            { value = "BOTTOMRIGHT", label = "Bottom right" },
        },
    },
    { key = "frameX", label = "X Offset", kind = "number", section = "position", default = -240 },
    { key = "frameY", label = "Y Offset", kind = "number", section = "position", default = -160 },
    {
        key = "frameStrata", label = "Layer", kind = "dropdown", section = "position",
        fallback = "MEDIUM",
        values = {
            { value = "LOW", label = "Low" },
            { value = "MEDIUM", label = "Medium" },
            { value = "HIGH", label = "High" },
            { value = "DIALOG", label = "Dialog" },
        },
    },

    ------------------------------------------------------------------ when ---
    {
        key = "showInParty", label = "In A Party", kind = "checkbox", section = "when",
        default = true,
    },
    {
        key = "showInRaid", label = "In A Raid", kind = "checkbox", section = "when",
        default = true,
    },
}

function EditMode:BuildSchema()
    if self.schema then return self.schema end

    self.schema = PeaversCommons.SettingsSchema:New({
        config = PRC.Config,
        sections = self.SECTIONS,
        entries = self.ENTRIES,
        apply = function() PRC.ApplySetting() end,
    })

    return self.schema
end

local function SavePosition(frame, point, x, y)
    local config = PRC.Config
    local _, _, relativePoint = frame:GetPoint()

    config.framePoint = point
    config.frameRelativePoint = relativePoint or point
    config.frameX = x
    config.frameY = y
    config:Save()
end

function EditMode:Register()
    if not PeaversCommons.EditMode or not PeaversCommons.EditMode.available then
        return false
    end
    if not (PRC.Core and PRC.Core.display) then return false end
    if self.registered then return true end

    local config = PRC.Config

    PeaversCommons.EditMode:Register({
        frame = PRC.Core.display.anchor,
        name = "Peavers Roll Call",
        schema = self:BuildSchema(),
        default = {
            point = config.framePoint or "TOPRIGHT",
            x = config.frameX or -240,
            y = config.frameY or -160,
        },
        onPositionChanged = SavePosition,

        onEnter = function()
            -- Edit Mode drags the board through its own overlay, so the
            -- board's own drag cover must not answer the same drag.
            if PRC.Core.unlocked then PRC.Core:SetUnlocked(false) end
            PRC.Core:SetEditing(true)
            PRC.Core.display.anchor:Show()
        end,
        onExit = function()
            PRC.Core:SetEditing(false)
            PRC.ApplySetting()
        end,
    })

    self.registered = true
    return true
end

return EditMode
