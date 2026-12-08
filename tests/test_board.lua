--------------------------------------------------------------------------------
-- The board: how long a drop stays, and what happens to one nobody closes.
--
-- Driven with a fake clock and a timer queue that runs only when told to, so
-- each case can say exactly when the time passes.
--------------------------------------------------------------------------------

local here = debug.getinfo(1, "S").source:sub(2)
local testsDir = here:match("^(.*)[/\\][^/\\]+$") or "."
local h = dofile(testsDir .. "/harness.lua")

local _, PRC = h.load("src/Core/Model.lua")
h.load("src/Core/Board.lua", PRC)
local Model, Board = PRC.Model, PRC.Board

local LINK = "|cffa335ee|Hitem:1::::::::80:::::|h[Ring]|h|r"
local LINK2 = "|cffa335ee|Hitem:2::::::::80:::::|h[Cloak]|h|r"

local function Rig()
    local rig = { t = 0, timers = {}, changed = 0, lists = 0, expired = {}, held = {} }
    rig.board = Board.New({
        now = function() return rig.t end,
        after = function(sec, fn) rig.timers[#rig.timers + 1] = { at = rig.t + sec, fn = fn } end,
        linger = function() return 45 end,
        isHeld = function(drop) return rig.held[drop.key] == true end,
        onChanged = function() rig.changed = rig.changed + 1 end,
        onListChanged = function() rig.lists = rig.lists + 1 end,
        onExpire = function(drop) rig.expired[#rig.expired + 1] = drop.key end,
    })
    -- Move the clock and fire whatever came due, in order, including timers
    -- those timers set.
    function rig.advance(seconds)
        local target = rig.t + seconds
        while true do
            local nextIndex
            for i, timer in ipairs(rig.timers) do
                if timer.at <= target and (not nextIndex or timer.at < rig.timers[nextIndex].at) then
                    nextIndex = i
                end
            end
            if not nextIndex then break end
            local timer = table.remove(rig.timers, nextIndex)
            rig.t = timer.at
            timer.fn()
        end
        rig.t = target
    end
    return rig
end

--------------------------------------------------------------------------------
print("Adding")
--------------------------------------------------------------------------------

local rig = Rig()
local a, isNew = rig.board:Add("a", LINK, 0, 60)
h.truthy(isNew, "first add is new")
local again, isNew2 = rig.board:Add("a", LINK, 0, 60)
h.equal(again, a, "adding the same key returns the drop already there")
h.equal(isNew2, false, "and says it is not new")
rig.board:Add("b", LINK2, 1, 60)
h.equal(rig.board.active[1].key, "b", "newest first")
h.equal(rig.lists, 2, "each new drop relays the list once")

--------------------------------------------------------------------------------
print("Lingering")
--------------------------------------------------------------------------------

Model.SetRoller(a, "Brakka", { state = "need", roll = 87 })
Model.Resolve(a, "Brakka", false, rig.t)
rig.board:Changed(a)
rig.board:Changed(a)
rig.advance(44)
h.equal(#rig.expired, 0, "still lingering at 44 seconds")
rig.advance(2)
h.equal(rig.expired[1], "a", "expired after the linger time, once")
h.equal(#rig.expired, 1, "two Changed calls did not schedule two expiries")

h.truthy(rig.board:Remove("a"), "removed after its fade")
h.equal(rig.board:Get("a"), nil, "gone from the board")
h.equal(rig.board.history[1].key, "a", "and kept in the history")

--------------------------------------------------------------------------------
print("Held under the cursor")
--------------------------------------------------------------------------------

rig = Rig()
local held = rig.board:Add("h", LINK, 0, 60)
Model.Resolve(held, nil, true, 0)
rig.held.h = true
rig.board:Changed(held)
rig.advance(60)
h.equal(#rig.expired, 0, "a drop being read does not leave")
rig.held.h = false
rig.advance(3)
h.equal(rig.expired[1], "h", "it leaves once the cursor moves off")

--------------------------------------------------------------------------------
print("Nobody closes it")
--------------------------------------------------------------------------------

rig = Rig()
local stuck = rig.board:Add("s", LINK, 0, 60)
rig.advance(89)
h.equal(stuck.resolvedAt, nil, "open until the window plus grace")
rig.advance(2)
h.truthy(stuck.resolvedAt ~= nil, "closed after the window plus grace")
h.equal(stuck.expired, true, "marked as expired, not as a result")
h.equal(Model.Winner(stuck), nil, "with no winner")
rig.advance(46)
h.equal(rig.expired[1], "s", "and it lingers like any other")

-- A drop closed in time is not later closed again by its timeout.
rig = Rig()
local fine = rig.board:Add("f", LINK, 0, 60)
Model.Resolve(fine, "X", false, 10)
rig.board:Changed(fine)
rig.board:Remove("f")
rig.advance(200)
h.equal(fine.expired, nil, "a removed drop's timeout does nothing")

-- Learning the window later moves the timeout.
rig = Rig()
local late = rig.board:Add("l", LINK, 0, nil)
rig.board:SetTiming(late, 0, 20)
rig.advance(51)
h.equal(late.expired, true, "the shorter window learned later applies")

--------------------------------------------------------------------------------
print("Matching chat lines to drops")
--------------------------------------------------------------------------------

rig = Rig()
local first = rig.board:Add("c1", LINK, 0, 60)
local second = rig.board:Add("c2", LINK, 1, 60)
h.equal(rig.board:FindOpenByLink(Model.LinkKey(LINK)), first, "two of one item: the older is settled first")
Model.Resolve(first, "X", false, 5)
h.equal(rig.board:FindOpenByLink(Model.LinkKey(LINK)), second, "then the newer")
rig.t = 8
h.equal(rig.board:FindRecentByLink(Model.LinkKey(LINK), 10), first, "a late line finds the drop just closed")
rig.t = 30
h.equal(rig.board:FindRecentByLink(Model.LinkKey(LINK), 10), nil, "but not one closed long ago")

--------------------------------------------------------------------------------
print("Recall")
--------------------------------------------------------------------------------

rig = Rig()
for i = 1, 3 do
    local d = rig.board:Add("r" .. i, LINK, i, 60)
    Model.Resolve(d, "X", false, i)
    rig.board:Remove("r" .. i)
end
h.equal(#rig.board.history, 3, "three in history")
h.equal(rig.board:Recall(2), 2, "two recalled")
h.equal(rig.board.active[1].key, "r3", "the newest comes back on top")
h.equal(rig.board.active[2].key, "r2", "then the one before it")
h.equal(#rig.board.history, 1, "one left behind")
rig.advance(46)
h.equal(#rig.expired, 2, "recalled drops linger again")

--------------------------------------------------------------------------------
print("Bounds")
--------------------------------------------------------------------------------

rig = Rig()
local firstOpen = rig.board:Add("open", LINK, 0, 60)
for i = 1, 45 do
    local d = rig.board:Add("k" .. i, LINK2, i, 60)
    if i < 10 then Model.Resolve(d, "X", false, i) end
end
h.equal(#rig.board.active, 40, "the board holds at most forty")
h.equal(rig.board:Get("open"), firstOpen, "called drops went first, the open one stayed")

h.finish()
