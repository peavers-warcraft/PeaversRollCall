local _, PRC = ...

--------------------------------------------------------------------------------
-- Sources
--
-- Where the rolls come from. Exactly one source runs, chosen by what the client
-- offers rather than by which client it claims to be:
--
--   History - the loot history API (retail, and Forever, which is a retail
--             client on a 1.x version number). Per drop it gives every
--             member's name, class, choice and roll, and the winner, straight
--             from the server. No chat is read at all.
--
--   Chat    - everything else (Era, Anniversary, Mists). The roll window says
--             an item is up; the loot channel then says who chose what, who
--             rolled what and who won. Read with ChatParser, in the client's
--             own language.
--
-- Every value from the client passes through Plain first. On clients with
-- secret values a field can come back as something that errors when compared
-- or concatenated; such a value is treated as absent, so the worst case is a
-- leaf missing a detail, never a Lua error mid-raid.
--------------------------------------------------------------------------------

local PeaversCommons = _G.PeaversCommons

local Model = PRC.Model
local ChatParser = PRC.ChatParser

local Sources = {}
PRC.Sources = Sources

local function Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

--------------------------------------------------------------------------------
-- The group
--------------------------------------------------------------------------------

-- Short name -> class token, for the chat source, which learns names from lines
-- that carry no class.
local roster = {}
local rosterList = {}

local function GroupUnits()
    local units = {}
    if IsInRaid and IsInRaid() then
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            units[#units + 1] = "raid" .. i
        end
    else
        units[1] = "player"
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    return units
end

function Sources.RefreshRoster()
    roster = {}
    rosterList = {}
    for _, unit in ipairs(GroupUnits()) do
        if UnitExists(unit) then
            local name = Plain((UnitName(unit)))
            local _, token = UnitClass(unit)
            local class = Plain(token)
            if type(name) == "string" and name ~= "" and name ~= UNKNOWNOBJECT then
                roster[name] = class or roster[name]
                rosterList[#rosterList + 1] = name
            end
        end
    end
end

local function PlayerName()
    return Plain((UnitName("player"))) or "You"
end

--- Whether drops should be shown at all, given the kind of group.
function Sources.Wanted()
    local config = PRC.Config
    if IsInRaid and IsInRaid() then return config.showInRaid ~= false end
    return config.showInParty ~= false
end

--------------------------------------------------------------------------------
-- The roll window: how long a roll lasts
--------------------------------------------------------------------------------

-- The roll window carries the length of the roll; the loot history reports its
-- own timing in units it does not name. So the window's figure is remembered
-- per item for a few seconds, and whichever of the two arrives second joins
-- them up.
local recentStarts = {}
local START_MEMORY = 10

local function RememberStart(rollID, rollTime)
    local link = Plain(GetLootRollItemLink and GetLootRollItemLink(rollID))
    local key = Model.LinkKey(link)
    if not key then return nil end

    local ms = tonumber(Plain(rollTime))
    local duration = ms and ms > 0 and ms / 1000 or nil
    local start = { at = GetTime(), duration = duration, link = link, rollID = rollID }
    recentStarts[key] = start
    return start, key
end

local function RecentStart(linkKey)
    local start = linkKey and recentStarts[linkKey]
    if start and GetTime() - start.at <= START_MEMORY then return start end
    return nil
end

--------------------------------------------------------------------------------
-- History source
--------------------------------------------------------------------------------

local History = {}

local STATE_FROM_ENUM = {}
do
    local enum = _G.Enum
    local S = enum and enum.EncounterLootDropRollState
    if S then
        if S.NeedMainSpec then STATE_FROM_ENUM[S.NeedMainSpec] = "need" end
        if S.NeedOffSpec then STATE_FROM_ENUM[S.NeedOffSpec] = "offspec" end
        if S.Transmog then STATE_FROM_ENUM[S.Transmog] = "transmog" end
        if S.Greed then STATE_FROM_ENUM[S.Greed] = "greed" end
        if S.NoRoll then STATE_FROM_ENUM[S.NoRoll] = "pending" end
        if S.Pass then STATE_FROM_ENUM[S.Pass] = "pass" end
    end
end

function History:Read(board, encounterID, lootListID, info, bulk)
    if type(info) ~= "table" then return end

    local link = Plain(info.itemHyperlink)
    if type(link) ~= "string" then return end

    local startTime = Plain(info.startTime)
    local key = "h:" .. tostring(encounterID) .. ":" .. tostring(lootListID) .. ":" .. tostring(startTime)

    local drop = board:Get(key)
    if not drop then
        -- A whole-encounter refresh replays every drop from earlier in the
        -- instance, and those were shown when they happened. From that path
        -- only a drop still being rolled on is news. A single-drop update is
        -- always news, even one that arrives already called: a player offered
        -- no roll may first hear of a drop when it is settled.
        if bulk and (Plain(info.winner) or Plain(info.allPassed)) then return end
        if not Sources.Wanted() then return end

        local now = GetTime()
        local startedAt, duration = Model.NormaliseTiming(startTime, Plain(info.duration), now)
        local start = RecentStart(Model.LinkKey(link))
        if start and start.duration then startedAt, duration = start.at, start.duration end

        drop = board:Add(key, link, startedAt, duration)
    end

    local rolls = Plain(info.rollInfos)
    if type(rolls) == "table" then
        for i = 1, #rolls do
            local r = rolls[i]
            local name = Plain(r.playerName)
            if type(name) == "string" then
                local isSelf = Plain(r.isSelf)
                Model.SetRoller(drop, name, {
                    class = Plain(r.playerClass),
                    state = STATE_FROM_ENUM[Plain(r.state)],
                    roll = tonumber(Plain(r.roll)),
                    isSelf = isSelf and true or nil,
                })
            end
        end
    end

    local winner = Plain(info.winner)
    local winnerName = type(winner) == "table" and Plain(winner.playerName) or nil
    local allPassed = Plain(info.allPassed) and true or false
    if type(winnerName) == "string" or allPassed then
        Model.Resolve(drop, type(winnerName) == "string" and winnerName or nil, allPassed, GetTime())
    end
    drop.tied = Plain(info.isTied) and true or false

    board:Changed(drop)
end

function History:Start(board)
    local events = PeaversCommons.Events
    local api = _G.C_LootHistory

    events:RegisterEvent("LOOT_HISTORY_UPDATE_DROP", function(_, encounterID, lootListID)
        encounterID, lootListID = Plain(encounterID), Plain(lootListID)
        if not (encounterID and lootListID) then return end
        self:Read(board, encounterID, lootListID, api.GetSortedInfoForDrop(encounterID, lootListID))
    end)

    events:RegisterEvent("LOOT_HISTORY_UPDATE_ENCOUNTER", function(_, encounterID)
        encounterID = Plain(encounterID)
        if not encounterID or not api.GetSortedDropsForEncounter then return end
        local drops = Plain(api.GetSortedDropsForEncounter(encounterID))
        if type(drops) ~= "table" then return end
        for i = 1, #drops do
            local lootListID = Plain(drops[i].lootListID)
            if lootListID then self:Read(board, encounterID, lootListID, drops[i], true) end
        end
    end)

    -- The roll window opens alongside the history entry; whichever came second
    -- carries the window's length across to the drop.
    events:RegisterEvent("START_LOOT_ROLL", function(_, rollID, rollTime)
        local start, linkKey = RememberStart(rollID, rollTime)
        if not start or not start.duration then return end
        local drop = board:FindOpenByLink(linkKey)
        if drop and drop.duration ~= start.duration then
            board:SetTiming(drop, start.at, start.duration)
        end
    end)
end

--------------------------------------------------------------------------------
-- Chat source
--------------------------------------------------------------------------------

local Chat = {}
local chatCounter = 0

local function ChatKey()
    chatCounter = chatCounter + 1
    return "c:" .. chatCounter
end

function Chat:Open(board, link, startedAt, duration)
    local drop = board:Add(ChatKey(), link, startedAt, duration)

    -- Everybody in the group is offered the roll, so everybody starts out as
    -- waiting. Anybody who never answers - out of range, offline - is shown as
    -- such once the drop is called.
    local me = PlayerName()
    for _, name in ipairs(rosterList) do
        Model.SetRoller(drop, name, { class = roster[name], isSelf = name == me or nil })
    end
    return drop
end

function Chat:OnStart(board, rollID, rollTime)
    if not Sources.Wanted() then return end
    local start, linkKey = RememberStart(rollID, rollTime)
    if not start then return end

    -- A second window for the same item is a second copy of it, not the same
    -- drop seen twice.
    local drop = self:Open(board, start.link, start.at, start.duration)
    drop.rollID = rollID
    drop.linkKey = linkKey
    board:Changed(drop)
end

function Chat:OnLine(board, msg)
    local line = self.parser:Parse(Plain(msg))
    if not line then return end

    local linkKey = Model.LinkKey(line.item)
    local drop = board:FindOpenByLink(linkKey) or board:FindRecentByLink(linkKey, 10)
    if not drop then
        -- A roll the player had no window for. Shown all the same: the point
        -- is seeing what the group did, not only what you were offered.
        if not Sources.Wanted() then return end
        drop = self:Open(board, line.item, GetTime(), nil)
    end

    local name = line.isSelf and PlayerName() or Model.ShortName(line.name)
    local now = GetTime()

    if line.kind == "allpassed" then
        Model.Resolve(drop, nil, true, now)
    elseif name then
        Model.SetRoller(drop, name, {
            class = roster[name],
            state = line.state,
            roll = line.roll,
            isSelf = line.isSelf or name == PlayerName() or nil,
        })
        if line.kind == "won" then
            Model.Resolve(drop, name, false, now)
        end
    end

    board:Changed(drop)
end

function Chat:Start(board)
    self.parser = ChatParser.New(_G)
    local events = PeaversCommons.Events

    events:RegisterEvent("START_LOOT_ROLL", function(_, rollID, rollTime)
        self:OnStart(board, rollID, rollTime)
    end)
    events:RegisterEvent("CHAT_MSG_LOOT", function(_, msg)
        self:OnLine(board, msg)
    end)
end

--------------------------------------------------------------------------------
-- Choosing
--------------------------------------------------------------------------------

function Sources.Mode()
    local api = _G.C_LootHistory
    if api and api.GetSortedInfoForDrop then return "history" end
    return "chat"
end

function Sources.Start(board)
    local events = PeaversCommons.Events
    events:RegisterEvent("GROUP_ROSTER_UPDATE", Sources.RefreshRoster)
    events:RegisterEvent("PLAYER_ENTERING_WORLD", Sources.RefreshRoster)
    Sources.RefreshRoster()

    if Sources.Mode() == "history" then
        History:Start(board)
    else
        Chat:Start(board)
    end
end

-- Exposed for the tests, which drive the chat path with a fake client.
Sources.Chat = Chat
Sources.History = History

return Sources
