local addonName, PRC = ...

local PeaversCommons = _G.PeaversCommons
local Utils = PeaversCommons.Utils

PRC.name = addonName
PRC.version = C_AddOns.GetAddOnMetadata(addonName, "Version") or "1.0.0"

PeaversCommons.SlashCommands:Register(addonName, "prc", {
    default = function()
        PRC.ConfigUI:OpenOptions()
    end,
    -- /prc test [raid] [retail] [classic], in any order.
    test = function(rest)
        rest = type(rest) == "string" and rest:lower() or ""
        local options = {
            raid = rest:find("raid") ~= nil,
            extra = rest:find("retail") ~= nil,
            late = rest:find("classic") ~= nil,
        }
        PRC.Core:Test(options)

        local what = options.raid and "a raid of twenty rolling on one item" or "a party rolling on two items"
        if options.extra then what = what .. ", with Off-spec and Transmog" end
        if options.late then what = what .. ", rolls shown at the end as on Classic" end
        Utils.Print(PRC, "Playing " .. what .. ".")
    end,
    recall = function()
        local restored = PRC.Core:Recall()
        if restored > 0 then
            Utils.Print(PRC, "Brought back " .. restored .. (restored == 1 and " drop." or " drops."))
        else
            Utils.Print(PRC, "Nothing has faded off the board yet.")
        end
    end,
    unlock = function()
        PRC.Core:SetUnlocked(true)
        Utils.Print(PRC, "Board unlocked - drag it into place, then /prc lock.")
    end,
    lock = function()
        PRC.Core:SetUnlocked(false)
        Utils.Print(PRC, "Board locked.")
    end,
    toggle = function()
        local unlocked = PRC.Core:ToggleUnlocked()
        Utils.Print(PRC, unlocked and "Board unlocked." or "Board locked.")
    end,
    clear = function()
        PRC.Core:Clear()
        Utils.Print(PRC, "Board cleared.")
    end,
    reset = function()
        PRC.Config:Reset()
        PRC.Core:ApplyConfig()
        if PRC.ConfigUI and PRC.ConfigUI.Rebuild then
            PRC.ConfigUI:Rebuild()
        end
        Utils.Print(PRC, "All settings restored to defaults.")
    end,
    help = function()
        Utils.Print(PRC, "Commands:")
        print("  /prc - Open settings")
        print("  /prc test - Play out a party rolling on two items")
        print("  /prc test raid - Play out a raid of twenty rolling on one")
        print("  /prc test retail - ...with Off-spec and Transmog columns")
        print("  /prc test classic - ...with the rolls shown at the end")
        print("  /prc recall - Bring back the drops that just faded")
        print("  /prc unlock - Show sample drops and drag the board")
        print("  /prc lock - Finish positioning")
        print("  /prc clear - Take every drop off the board")
        print("  /prc reset - Restore every setting to its default")
    end,
})

PeaversCommons.Events:Init(addonName, function()
    PRC.Config:Initialize()
    PRC.Core:Initialize()

    -- After Core, because it registers the frame Core builds.
    if PRC.EditMode then
        PRC.EditMode:Register()
    end

    if PRC.ConfigUI and PRC.ConfigUI.Initialize then
        PRC.ConfigUI:Initialize()
    end

    if PRC.Patrons and PRC.Patrons.Initialize then
        PRC.Patrons:Initialize()
    end

    C_Timer.After(0.5, function()
        PeaversCommons.SettingsUI:CreateRedirectPage(PRC, "PeaversRollCall", "Peavers Roll Call")
    end)

    if PeaversCommons.ConfigRegistry then
        PeaversCommons.ConfigRegistry:Register({
            name = "PeaversRollCall",
            displayName = "Roll Call",
            description = "Who won each loot roll, and who chose Need, Greed or Pass",
            addonRef = PRC,
            config = PRC.Config,
            pages = PRC.ConfigUI:GetPages(),
            order = 5,
        })
    end
end, {
    suppressAnnouncement = true
})

_G.PeaversRollCall = PRC
