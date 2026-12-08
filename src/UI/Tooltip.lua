local _, PRC = ...

--------------------------------------------------------------------------------
-- Tooltip
--
-- What a raid's leaf leaves out, on hover. The page lists the players who want
-- the item and only counts the rest; this names them - everybody who rolled,
-- best first, then who passed and who has not answered, a wrapped line each.
--------------------------------------------------------------------------------

local Model = PRC.Model
local Palette = PRC.Palette

local Tooltip = {}
PRC.Tooltip = Tooltip

local function Names(list)
    local names = {}
    for i = 1, #list do names[i] = Palette.Name(list[i]) end
    return table.concat(names, ", ")
end

function Tooltip:Show(leaf)
    local drop = leaf.drop
    if not drop or not GameTooltip then return end

    -- Opens away from the screen edge the board sits against.
    -- GetCenter is in the frame's own scale; the board has a scale setting, so
    -- it is brought to UIParent's before comparing with the screen's middle.
    local centerX = leaf.frame:GetCenter()
    local anchor = "ANCHOR_LEFT"
    if centerX and UIParent then
        centerX = centerX * leaf.frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
        if centerX < UIParent:GetWidth() / 2 then anchor = "ANCHOR_RIGHT" end
    end
    GameTooltip:SetOwner(leaf.frame, anchor)

    local r, g, b = Palette.Quality(drop.itemColor)
    GameTooltip:AddLine(drop.itemName or "", r, g, b)

    local passed, waiting = {}, {}
    local place = 0

    for _, roller in ipairs(Model.Ranked(drop)) do
        if roller.state == "pass" then
            passed[#passed + 1] = roller
        elseif roller.state == "pending" then
            waiting[#waiting + 1] = roller
        else
            place = place + 1
            local left = place .. ". " .. Palette.Name(roller, roller.isSelf and (roller.short .. " (you)") or nil)
            if roller.isWinner then left = left .. "  |cffffd100won|r" end
            GameTooltip:AddDoubleLine(left, Palette.Verdict(roller), 1, 1, 1, 1, 1, 1)
        end
    end

    if place == 0 and #passed == 0 and #waiting == 0 then
        GameTooltip:AddLine("Nobody has answered yet.", 1, 1, 1, true)
    end

    if #passed > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("|cff9a9aa0Passed:|r " .. Names(passed), 1, 1, 1, true)
    end

    if #waiting > 0 then
        GameTooltip:AddLine(" ")
        local label = drop.resolvedAt and "Didn't answer:" or "Waiting on:"
        GameTooltip:AddLine("|cff9a9aa0" .. label .. "|r " .. Names(waiting), 1, 1, 1, true)
    end

    if drop.expired then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("The game never announced a result for this one.", 0.6, 0.6, 0.6, true)
    end

    GameTooltip:Show()
end

return Tooltip
