local addonName, PRC = ...

--------------------------------------------------------------------------------
-- PeaversRollCall Configuration
--
-- Account-wide: where the board sits belongs to the screen, not to a
-- character, so this uses the flat (non-profile) ConfigManager variant.
--
-- There are no appearance settings. The ledger is drawn - paper, inks and a
-- typeface chosen together - and a font or colour picker would only be a way
-- to take it apart. Size is the board's scale.
--------------------------------------------------------------------------------

local PeaversCommons = _G.PeaversCommons
local ConfigManager = PeaversCommons.ConfigManager

PRC.name = PRC.name or addonName

local PRC_DEFAULTS = {
    frameStrata = "MEDIUM",
    scale = 1,

    -- Position of the board. The leaves hang from this point.
    framePoint = "TOPRIGHT",
    frameRelativePoint = "TOPRIGHT",
    frameX = -240,
    frameY = -160,

    -- Leaves
    cardSpacing = 12,
    maxCards = 5,
    maxOpen = 2,
    growDirection = "DOWN",
    lingerSeconds = 5,
    foldSettled = true,
    showTooltip = true,

    -- When
    showInParty = true,
    showInRaid = true,
}

local Config = ConfigManager:New(PRC, PRC_DEFAULTS, {
    savedVariablesName = "PeaversRollCallDB",
})
PRC.Config = Config

return Config
