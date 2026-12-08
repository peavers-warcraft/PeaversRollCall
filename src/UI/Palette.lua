local addonName, PRC = ...

--------------------------------------------------------------------------------
-- Palette
--
-- The ledger's materials: its inks, its paper and marks, its typefaces, and the
-- words for each answer. Everything that draws asks here, so the leaf, its
-- rows and the tooltip can never disagree about what Need is called or what
-- colour ink is.
--------------------------------------------------------------------------------

local PeaversCommons = _G.PeaversCommons
local Utils = PeaversCommons.Utils

local Palette = {}
PRC.Palette = Palette

--------------------------------------------------------------------------------
-- Media
--------------------------------------------------------------------------------

local MEDIA = "Interface\\AddOns\\" .. (addonName or "PeaversRollCall") .. "\\src\\Media\\"

-- Drawn from the mockup's own CSS by design/build_media.py.
Palette.TEXTURE = {
    paper = MEDIA .. "Paper.tga",
    foot = MEDIA .. "PaperFoot.tga",
    seal = MEDIA .. "Seal.tga",
    ring = MEDIA .. "Ring.tga",
    blot = MEDIA .. "Blot.tga",
    dot = MEDIA .. "Dot.tga",
    sweep = MEDIA .. "Sweep.tga",
    shine = MEDIA .. "Shine.tga",
    band = MEDIA .. "Band.tga",
    dots = MEDIA .. "Dots.tga",
}

-- IM Fell English, under the SIL Open Font License (see Media/Fonts/OFL.txt).
local FONT = {
    text = MEDIA .. "Fonts\\IMFeENrm28P.ttf",
    italic = MEDIA .. "Fonts\\IMFeENit28P.ttf",
    caps = MEDIA .. "Fonts\\IMFeENsc28P.ttf",
}
Palette.FONT = FONT

--------------------------------------------------------------------------------
-- Inks
--------------------------------------------------------------------------------

Palette.INK = { 0.180, 0.129, 0.078 }     -- #2e2114
Palette.SEPIA = { 0.478, 0.384, 0.251 }   -- #7a6240
Palette.RULE = { 0.690, 0.576, 0.361 }    -- #b0935c
Palette.TINT = { 0.290, 0.204, 0.094 }    -- #4a3418, always used faint
Palette.LEAF = { 0.722, 0.537, 0.169 }    -- the gold wash under the leader
Palette.LEAF_WON = { 0.839, 0.667, 0.259 } -- and under the winner

-- An item's quality colour is made to glow on a dark tooltip; written on
-- parchment most of them vanish. These are the same hues as ink.
local QUALITY_INK = {
    ["9d9d9d"] = { 0.36, 0.36, 0.36 },
    ["ffffff"] = Palette.INK,
    ["1eff00"] = { 0.09, 0.41, 0.06 },
    ["0070dd"] = { 0.043, 0.298, 0.588 },
    ["a335ee"] = { 0.388, 0.125, 0.612 },
    ["ff8000"] = { 0.66, 0.33, 0.04 },
    ["e6cc80"] = { 0.50, 0.40, 0.16 },
    ["00ccff"] = { 0.06, 0.45, 0.58 },
}

--- A drop's quality colour from its link, as the game draws it.
function Palette.Quality(hex)
    if type(hex) ~= "string" or #hex ~= 8 then return 1, 1, 1 end
    local r = tonumber(hex:sub(3, 4), 16) or 255
    local g = tonumber(hex:sub(5, 6), 16) or 255
    local b = tonumber(hex:sub(7, 8), 16) or 255
    return r / 255, g / 255, b / 255
end

--- The same quality, as an ink that reads on parchment.
function Palette.QualityInk(hex)
    local ink = type(hex) == "string" and QUALITY_INK[hex:sub(-6):lower()] or Palette.INK
    return ink[1], ink[2], ink[3]
end

--------------------------------------------------------------------------------
-- Words
--------------------------------------------------------------------------------

Palette.LABEL = {
    need = NEED or "Need",
    offspec = "Off-spec",
    transmog = "Transmog",
    disenchant = ROLL_DISENCHANT or "Disenchant",
    greed = GREED or "Greed",
    pass = PASS or "Pass",
    pending = "Waiting",
}

-- What stands at the head of each column. The three every client has use the
-- client's own words; the rest are short enough to fit a narrow column.
Palette.HEAD = {
    need = NEED or "Need",
    offspec = "Off",
    transmog = "Mog",
    disenchant = "DE",
    greed = GREED or "Greed",
    pass = PASS or "Pass",
}

--- "Need 87".
function Palette.Verdict(roller)
    if not roller then return "" end
    local label = Palette.LABEL[roller.state] or ""
    return roller.roll and (label .. " " .. roller.roll) or label
end

--------------------------------------------------------------------------------
-- Type
--------------------------------------------------------------------------------

-- What each font string was last set to, so writing a new number into a cell
-- does not set the same font again. Kept here rather than on the font string:
-- a widget is not ours to hang fields on.
local written = setmetatable({}, { __mode = "k" })

--- Set a font string's face, size and text in one go.
---
--- The ledger's face has Latin letters only. A name or an item written in
--- anything else would come out as blanks, so text with characters beyond
--- Latin-1 is set in the client's own font instead.
---@param fs table FontString
---@param style string "text", "italic" or "caps"
---@param size number
---@param text string|number|nil
function Palette.Write(fs, style, size, text)
    text = text == nil and "" or tostring(text)

    local face = FONT[style] or FONT.text
    if text:find("[\196-\244]") then
        face = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
    end

    local last = written[fs]
    if not last then
        last = {}
        written[fs] = last
    end
    if last.face ~= face or last.size ~= size then
        last.face, last.size = face, size
        Utils.SafeSetFont(fs, face, size, "")
    end

    fs:SetText(text)
end

--------------------------------------------------------------------------------
-- Classes
--------------------------------------------------------------------------------

local function Hex(r, g, b)
    local function Channel(v) return math.max(0, math.min(255, math.floor(v * 255 + 0.5))) end
    return string.format("ff%02x%02x%02x", Channel(r), Channel(g), Channel(b))
end

-- The loot history reports a class token ("WARRIOR"); older paths may give the
-- localised name. Both are accepted, the second through a reverse lookup built
-- once from the client's own tables.
local localisedToToken

local function ClassToken(class)
    if type(class) ~= "string" then return nil end
    if RAID_CLASS_COLORS and RAID_CLASS_COLORS[class] then return class end

    if not localisedToToken then
        localisedToToken = {}
        for _, names in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
            for token, localised in pairs(names) do
                localisedToToken[localised] = token
            end
        end
    end
    return localisedToToken[class]
end

---@return number r, number g, number b
function Palette.Class(class)
    local token = ClassToken(class)
    local color = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if color then return color.r, color.g, color.b end
    return 0.9, 0.9, 0.9
end

--- A name in its class colour, as an escape-coded string, for the tooltip.
function Palette.Name(roller, text)
    local r, g, b = Palette.Class(roller and roller.class)
    return "|c" .. Hex(r, g, b) .. (text or (roller and roller.short) or "?") .. "|r"
end

return Palette
