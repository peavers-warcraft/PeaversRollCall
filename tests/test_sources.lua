---@diagnostic disable: undefined-global, deprecated, duplicate-set-field, missing-fields
--------------------------------------------------------------------------------
-- The sources, end to end against a fake client: a Classic roll told through
-- the loot channel, and a retail roll told through the loot history, each
-- landing on a real Board as the drop a leaf would draw.
--------------------------------------------------------------------------------

local here = debug.getinfo(1, "S").source:sub(2)
local testsDir = here:match("^(.*)[/\\][^/\\]+$") or "."
local h = dofile(testsDir .. "/harness.lua")

--------------------------------------------------------------------------------
-- A fake client
--------------------------------------------------------------------------------

local clock = 100
local group = {
    player = { "Peavers", "DRUID" },
    party1 = { "Brakka", "WARRIOR" },
    party2 = { "Tov", "PALADIN" },
}
local rollLinks = {}

_G.GetTime = function() return clock end
_G.IsInRaid = function() return false end
_G.GetNumGroupMembers = function() return 3 end
_G.UnitExists = function(unit) return group[unit] ~= nil end
_G.UnitName = function(unit) return group[unit] and group[unit][1] end
_G.UnitClass = function(unit) local u = group[unit]; if u then return u[2], u[2] end end
_G.UNKNOWNOBJECT = "Unknown"
_G.GetLootRollItemLink = function(rollID) return rollLinks[rollID] end
_G.Enum = { EncounterLootDropRollState = {
    NeedMainSpec = 0, NeedOffSpec = 1, Transmog = 2, Greed = 3, NoRoll = 4, Pass = 5,
} }

_G.LOOT_ROLL_NEED = "%s has selected Need for: %s"
_G.LOOT_ROLL_GREED = "%s has selected Greed for: %s"
_G.LOOT_ROLL_PASSED = "%s passed on: %s"
_G.LOOT_ROLL_PASSED_SELF = "You passed on: %s"
_G.LOOT_ROLL_ROLLED_NEED = "Need Roll - %d for %s by %s"
_G.LOOT_ROLL_ROLLED_GREED = "Greed Roll - %d for %s by %s"
_G.LOOT_ROLL_WON = "%s won: %s"
_G.LOOT_ROLL_YOU_WON = "You won: %s"
_G.LOOT_ROLL_ALL_PASSED = "Everyone passed on: %s"

_G.PeaversCommons = { Events = { RegisterEvent = function() return true end } }

local PRC = { Config = { showInParty = true, showInRaid = true } }
h.load("src/Core/Model.lua", PRC)
h.load("src/Core/ChatParser.lua", PRC)
h.load("src/Core/Board.lua", PRC)
h.load("src/Core/Sources.lua", PRC)
local Model, Board, Sources = PRC.Model, PRC.Board, PRC.Sources

local function NewBoard()
    return Board.New({ now = function() return clock end })
end

local RING = "|cffa335ee|Hitem:1::::::::80:::::|h[Ring]|h|r"
local CLOAK = "|cffa335ee|Hitem:2::::::::80:::::|h[Cloak]|h|r"

Sources.RefreshRoster()
local Chat = Sources.Chat
Chat.parser = PRC.ChatParser.New(_G)

--------------------------------------------------------------------------------
print("Chat: a party roll")
--------------------------------------------------------------------------------

local board = NewBoard()
rollLinks[1] = RING
Chat:OnStart(board, 1, 60000)

local drop = board.active[1]
h.truthy(drop ~= nil, "the roll window opens a drop")
h.equal(#drop.rollers, 3, "the whole party is seated")
h.equal(drop.duration, 60, "the window's milliseconds become seconds")
h.equal(drop.byName.Peavers.isSelf, true, "the player is marked as themselves")
h.equal(drop.byName.Brakka.class, "WARRIOR", "classes come from the roster")

Chat:OnLine(board, "Brakka has selected Need for: " .. RING)
Chat:OnLine(board, "You passed on: " .. RING)
Chat:OnLine(board, "Tov has selected Greed for: " .. RING)
h.equal(drop.byName.Brakka.state, "need", "Brakka chose need")
h.equal(drop.byName.Peavers.state, "pass", "'You' is the player")
h.equal(drop.byName.You, nil, "and not a player called You")

Chat:OnLine(board, "Need Roll - 87 for " .. RING .. " by Brakka")
Chat:OnLine(board, "Brakka won: " .. RING)
h.equal(drop.byName.Brakka.roll, 87, "the roll is recorded")
h.equal(Model.Winner(drop).name, "Brakka", "Brakka won")
h.equal(Model.Ranked(drop)[1].name, "Brakka", "and leads the bar")
h.equal(#board.active, 1, "every line went to the one drop")

--------------------------------------------------------------------------------
print("Chat: two of the same item, and a roll with no window")
--------------------------------------------------------------------------------

board = NewBoard()
rollLinks[2], rollLinks[3] = CLOAK, CLOAK
Chat:OnStart(board, 2, 60000)
clock = clock + 1
Chat:OnStart(board, 3, 60000)
local older, newer = board.active[2], board.active[1]

Chat:OnLine(board, "Tov won: " .. CLOAK)
h.equal(Model.Winner(older).name, "Tov", "the first win settles the older copy")
h.equal(newer.resolvedAt, nil, "and leaves the newer open")
Chat:OnLine(board, "You won: " .. CLOAK)
h.equal(Model.Winner(newer).name, "Peavers", "the second goes to the newer copy")

Chat:OnLine(board, "Everyone passed on: " .. RING)
h.equal(#board.active, 3, "a roll with no window still gets a leaf")
h.equal(board.active[1].allPassed, true, "called as everyone passed")

Chat:OnLine(board, "Brakka receives loot: " .. RING .. ".")
h.equal(#board.active, 3, "plain loot lines are ignored")

--------------------------------------------------------------------------------
print("Chat: raids can be switched off")
--------------------------------------------------------------------------------

board = NewBoard()
_G.IsInRaid = function() return true end
PRC.Config.showInRaid = false
rollLinks[4] = RING
Chat:OnStart(board, 4, 60000)
Chat:OnLine(board, "Brakka won: " .. RING)
h.equal(#board.active, 0, "nothing shown in a raid when raids are off")
_G.IsInRaid = function() return false end
PRC.Config.showInRaid = true

--------------------------------------------------------------------------------
print("History: a retail roll")
--------------------------------------------------------------------------------

local History = Sources.History
board = NewBoard()

local function Info(rolls, winner, allPassed)
    return {
        itemHyperlink = RING,
        startTime = clock,
        duration = 60000,
        rollInfos = rolls,
        winner = winner,
        allPassed = allPassed,
    }
end

local opening = Info({
    { playerName = "Brakka-Draenor", playerClass = "WARRIOR", state = 4 },
    { playerName = "Peavers", playerClass = "DRUID", state = 4, isSelf = true },
})
opening.startTime = 100
History:Read(board, 2001, 1, opening)
drop = board.active[1]
h.truthy(drop ~= nil, "an open history drop is shown")
h.equal(drop.duration, 60, "duration in milliseconds is read as seconds")
h.equal(drop.byName["Brakka-Draenor"].short, "Brakka", "realm kept in the key, dropped for display")
h.equal(drop.byName["Brakka-Draenor"].state, "pending", "NoRoll is waiting")

local rolled = Info({
    { playerName = "Brakka-Draenor", playerClass = "WARRIOR", state = 1, roll = 64 },
    { playerName = "Peavers", playerClass = "DRUID", state = 0, roll = 12, isSelf = true },
})
rolled.startTime = 100
History:Read(board, 2001, 1, rolled)
h.equal(drop.byName.Peavers.state, "need", "main-spec need")
h.equal(drop.byName["Brakka-Draenor"].state, "offspec", "off-spec need")
h.equal(Model.Leader(drop).name, "Peavers", "main spec leads off-spec despite the lower roll")

local called = Info(rolled.rollInfos, { playerName = "Peavers" }, false)
called.startTime = 100
History:Read(board, 2001, 1, called)
h.equal(Model.Winner(drop).name, "Peavers", "the server's winner is taken")
h.equal(#board.active, 1, "updates land on the same drop")

local old = Info({}, { playerName = "Tov" }, false)
old.startTime = 50
History:Read(board, 1999, 4, old, true)
h.equal(#board.active, 1, "a settled drop from an encounter refresh is not news")
History:Read(board, 1999, 4, old)
h.equal(#board.active, 2, "but a settled single-drop update is")

-- Secret values: a field the client will not reveal is treated as absent.
_G.issecretvalue = function(v) return v == "SECRET" end
local secret = Info({ { playerName = "SECRET", state = 3 }, { playerName = "Tov", state = "SECRET" } })
secret.startTime = 300
History:Read(board, 2002, 1, secret)
h.equal(board.active[1].byName.SECRET, nil, "a secret name is skipped")
h.equal(board.active[1].byName.Tov.state, "pending", "a secret state is unknown, not an error")
_G.issecretvalue = nil

h.finish()
