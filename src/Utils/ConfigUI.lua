local addonName, PRC = ...

--------------------------------------------------------------------------------
-- ConfigUI
--
-- One page: what the addon is, how to move it, and the buttons you want while
-- playing. Every setting lives in the Edit Mode schema next door, so the two
-- surfaces cannot disagree.
--------------------------------------------------------------------------------

local ConfigUI = {}
PRC.ConfigUI = ConfigUI

local PeaversCommons = _G.PeaversCommons
if not PeaversCommons then
    print("|cffff0000Error:|r PeaversCommons not found.")
    return
end

local ConfigUIUtils = PeaversCommons.ConfigUIUtils

function ConfigUI:BuildInfoPage(parentFrame)
    ConfigUIUtils.BuildInfoPageWithEditMode(parentFrame, "Roll Call", {
        "Every drop the group rolls on is a leaf of a parchment ledger: " ..
            "players down the side, Need, Greed and Pass across the top, and " ..
            "each roll inked into its square as it lands. When the roll is " ..
            "called the winning number is ringed in red and a wax seal comes " ..
            "down on the page. It works the same in a party and a raid.",

        { command = "/prc", desc = "open the settings" },
        { command = "/prc test", desc = "play out a party rolling on two items" },
        { command = "/prc test raid", desc = "play out a raid of twenty rolling on one" },
        { command = "/prc test retail", desc = "the same, with Off-spec and Transmog columns" },
        { command = "/prc test classic", desc = "the same, with the rolls shown at the end" },
        { command = "/prc recall", desc = "bring back the drops that just faded" },
        { command = "/prc unlock", desc = "show sample drops and drag the board" },
        { command = "/prc lock", desc = "finish positioning" },
        { command = "/prc clear", desc = "take every drop off the board" },
        { command = "/prc reset", desc = "restore every setting to its default" },

        {
            button = {
                text = "Play A Party Roll",
                onClick = function()
                    if PRC.Core then PRC.Core:Test() end
                end,
            },
        },
        {
            button = {
                text = "Play A Raid Roll",
                onClick = function()
                    if PRC.Core then PRC.Core:Test({ raid = true }) end
                end,
            },
        },
        {
            button = {
                text = "Unlock To Drag",
                onClick = function()
                    if PRC.Core then PRC.Core:SetUnlocked(true) end
                end,
            },
        },
        {
            button = {
                text = "Lock In Place",
                onClick = function()
                    if PRC.Core then PRC.Core:SetUnlocked(false) end
                end,
            },
        },

        { header = "Reading a leaf" },
        "The heading has the item and, under it, how many have answered; the " ..
            "number in the corner and the line beneath run down with the roll " ..
            "timer. Each player has a row and each choice a column, and a roll " ..
            "is written where the two meet - a dash for a pass. A gold band " ..
            "sits under whoever is ahead. When the roll is called the band " ..
            "brightens, the winning number is ringed and the heading says who won. " ..
            "A few seconds later the leaf fades; how many is a setting. Set to " ..
            "stay 8 seconds or longer, it first folds down to its heading.",

        { header = "In a raid" },
        "A raid's leaf lists only the players who want the item, best claim " ..
            "first, and counts the rest underneath. Hover it for who passed and " ..
            "who has not answered. When a boss drops several items, the first " ..
            "few leaves are open and the others wait folded, still counting " ..
            "down, until there is room.",

        { header = "The pointer" },
        "Hover a folded leaf to open it again. Hover the icon for the item " ..
            "itself, and shift-click it to link it in chat. A leaf under the " ..
            "pointer does not fade.",

        { header = "Where the rolls come from" },
        "On retail the game's own loot history reports every member's choice, " ..
            "roll and the winner, so nothing is guessed. On Classic clients, " ..
            "which have no loot history, the roll lines in the loot channel are " ..
            "read instead, in whatever language the client is in. Classic only " ..
            "says what was rolled when the window closes, so a choice is marked " ..
            "with a dot until then.",

        { header = "Built for performance" },
        "A leaf at rest costs nothing: it is redrawn only when a roll changes, " ..
            "and the timer line is run by the client's own animation system. " ..
            "The one frame handler in the addon runs only while something on " ..
            "the board is actually moving, and switches itself off when it stops.",
    }, {
        title = "the roll board",
        select = "the roll board",
        reset = function()
            PRC.Config:Reset()
            if PRC.ApplySetting then PRC.ApplySetting() end
            if PeaversCommons.EditModePanel then
                PeaversCommons.EditModePanel:Refresh()
            end
        end,
    })
end

function ConfigUI:GetPages()
    return {
        { key = "info", label = "Information", builder = function(f) self:BuildInfoPage(f) end },
    }
end

-- Ask PeaversConfig to rebuild its cached pages, after a reset left the
-- controls on screen bound to a config table that no longer exists. Deferred a
-- frame so the click that triggered it has returned first.
function ConfigUI:Rebuild()
    local PeaversConfig = _G.PeaversConfig
    local contentArea = PeaversConfig and PeaversConfig.ContentArea
    if not contentArea or not contentArea.InvalidateCache then return end

    C_Timer.After(0, function()
        contentArea:InvalidateCache(addonName)
        if contentArea.ShowAddon then
            contentArea:ShowAddon(addonName)
        end
    end)
end

function ConfigUI:OpenOptions()
    if _G.PeaversConfig and _G.PeaversConfig.MainFrame then
        _G.PeaversConfig.MainFrame:Show()
        _G.PeaversConfig.MainFrame:SelectAddon("PeaversRollCall")
        return
    end

    if Settings and Settings.OpenToCategory then
        if PRC.directSettingsCategoryID then
            if pcall(Settings.OpenToCategory, PRC.directSettingsCategoryID) then return end
        end
        if PRC.directCategoryID then
            if pcall(Settings.OpenToCategory, PRC.directCategoryID) then return end
        end
    end

    if SettingsPanel then
        SettingsPanel:Open()
    end
end

function ConfigUI:BuildIntoFrame(parentFrame)
    self:BuildInfoPage(parentFrame)
    return parentFrame
end

function ConfigUI:Initialize()
end

return ConfigUI
