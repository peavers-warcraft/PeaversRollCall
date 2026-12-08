local _, PRC = ...

--------------------------------------------------------------------------------
-- Board
--
-- The drops on show, newest first, and how long each of them stays.
--
-- A drop arrives open, is changed any number of times while people answer, is
-- called (a winner, or everybody passed), lingers long enough to be read, and
-- then leaves. The board owns that lifecycle and nothing else: it never draws,
-- and it never reads the client. Time and timers come in through the hooks
-- handed to New, so the tests drive it with a fake clock.
--
-- Timers cannot be cancelled on every client, so each scheduled check carries
-- the drop's generation at the time it was set; a check that wakes up to find
-- the drop has moved on since does nothing.
--
-- Hooks:
--   now()               the current time, in seconds
--   after(sec, fn)      run fn once, sec seconds from now
--   linger()            how long a called drop stays, in seconds
--   isHeld(drop)        true while the player is reading it (mouse over)
--   onChanged(drop)     one drop changed; redraw it
--   onListChanged()     drops were added or removed; lay the stack out again
--   onExpire(drop)      a drop's time is up; fade it, then call Remove
--------------------------------------------------------------------------------

local Model = PRC.Model

local Board = {}
Board.__index = Board
PRC.Board = Board

-- How long an open drop may go unanswered before the board gives up on it. The
-- game's own roll window is at most a few minutes; a drop the source never
-- closes - a missed event, a reload mid-roll - must not sit there forever.
local OPEN_GRACE = 30
local OPEN_FALLBACK = 300

-- Bounds, so a long raid night cannot grow anything without limit.
local MAX_ACTIVE = 40
local MAX_HISTORY = 20

-- A drop brought back with recall was asked for, to be read: it stays at least
-- this long however short the setting.
local RECALL_LINGER = 20

local function Noop() end

function Board.New(hooks)
    hooks = hooks or {}
    local self = setmetatable({}, Board)

    self.now = hooks.now or function() return 0 end
    self.after = hooks.after or Noop
    self.linger = hooks.linger or function() return 45 end
    self.isHeld = hooks.isHeld or function() return false end
    self.onChanged = hooks.onChanged or Noop
    self.onListChanged = hooks.onListChanged or Noop
    self.onExpire = hooks.onExpire or Noop

    self.active = {}
    self.byKey = {}
    self.history = {}

    return self
end

--------------------------------------------------------------------------------
-- Finding drops
--------------------------------------------------------------------------------

function Board:Get(key)
    return self.byKey[key]
end

--- The oldest drop of this item that is still open. Chat lines name an item,
--- not a roll, so two of the same item rolling at once are told apart by order:
--- the game settles them in the order it opened them.
---@param linkKey string
function Board:FindOpenByLink(linkKey)
    for i = #self.active, 1, -1 do
        local drop = self.active[i]
        if drop.linkKey == linkKey and not drop.resolvedAt then return drop end
    end
    return nil
end

--- The newest drop of this item called within the last `within` seconds - for
--- a line that arrives just after the drop it belongs to was closed.
function Board:FindRecentByLink(linkKey, within)
    local now = self.now()
    for i = 1, #self.active do
        local drop = self.active[i]
        if drop.linkKey == linkKey and drop.resolvedAt and now - drop.resolvedAt <= within then
            return drop
        end
    end
    return nil
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

--- Put a new drop on the board, or return the one already there.
---@return table drop, boolean isNew
function Board:Add(key, link, startedAt, duration)
    local existing = self.byKey[key]
    if existing then return existing, false end

    local drop = Model.NewDrop(key, link, startedAt or self.now(), duration)
    drop.generation = 0

    table.insert(self.active, 1, drop)
    self.byKey[key] = drop

    -- Over the bound, the oldest called drop goes first; only if every drop is
    -- still open does the very oldest go.
    while #self.active > MAX_ACTIVE do
        local victim
        for i = #self.active, 1, -1 do
            if self.active[i].resolvedAt then victim = i break end
        end
        self:RemoveAt(victim or #self.active)
    end

    self:ScheduleOpenTimeout(drop)
    self.onListChanged()
    return drop, true
end

--- A source has changed a drop. Redraws it, and starts the linger clock the
--- first time it is seen called.
function Board:Changed(drop)
    if not self.byKey[drop.key] then return end

    if drop.resolvedAt and not drop.lingering then
        drop.lingering = true
        drop.generation = drop.generation + 1
        -- Kept on the drop so whatever draws it knows how long it has.
        drop.lingerFor = math.max(self.linger(), drop.recalled and RECALL_LINGER or 0)
        self:ScheduleLinger(drop, drop.lingerFor)
    end

    self.onChanged(drop)
end

--- The roll window's length arrived after the drop did - the loot history and
--- the roll window report separately. Restarts the open timeout to match.
function Board:SetTiming(drop, startedAt, duration)
    if drop.duration == duration and drop.startedAt == startedAt then return end
    drop.startedAt = startedAt or drop.startedAt
    drop.duration = duration
    drop.version = drop.version + 1
    if not drop.resolvedAt then
        drop.generation = drop.generation + 1
        self:ScheduleOpenTimeout(drop)
    end
    self.onChanged(drop)
end

function Board:ScheduleOpenTimeout(drop)
    local generation = drop.generation
    local wait = (drop.duration or OPEN_FALLBACK) + OPEN_GRACE
        - math.max(0, self.now() - (drop.startedAt or self.now()))

    self.after(math.max(1, wait), function()
        if self.byKey[drop.key] ~= drop or drop.generation ~= generation then return end
        if drop.resolvedAt then return end

        -- Nobody called it. Close it as it stands, so it says "no result"
        -- rather than "rolling" forever, and let it linger like any other.
        drop.expired = true
        Model.Resolve(drop, nil, false, self.now())
        self:Changed(drop)
    end)
end

function Board:ScheduleLinger(drop, seconds)
    local generation = drop.generation

    self.after(math.max(1, seconds), function()
        if self.byKey[drop.key] ~= drop or drop.generation ~= generation then return end

        -- Somebody is reading it. Look again shortly rather than pull it out
        -- from under the cursor.
        if self.isHeld(drop) then
            drop.generation = drop.generation + 1
            self:ScheduleLinger(drop, 2)
            return
        end

        self.onExpire(drop)
    end)
end

function Board:RemoveAt(index)
    local drop = table.remove(self.active, index)
    if not drop then return end

    self.byKey[drop.key] = nil
    drop.generation = drop.generation + 1

    if drop.resolvedAt and not drop.sample then
        table.insert(self.history, 1, drop)
        if #self.history > MAX_HISTORY then
            table.remove(self.history)
        end
    end
end

--- Take a drop off the board. Called by the display once its fade has played.
function Board:Remove(key)
    for i = 1, #self.active do
        if self.active[i].key == key then
            self:RemoveAt(i)
            self.onListChanged()
            return true
        end
    end
    return false
end

--- Put the last few called drops back on the board for another read.
---@param count integer
---@return integer restored
function Board:Recall(count)
    local restored = 0

    for i = math.min(count, #self.history), 1, -1 do
        local drop = table.remove(self.history, i)
        if drop and not self.byKey[drop.key] then
            drop.lingering = false
            drop.recalled = true
            table.insert(self.active, 1, drop)
            self.byKey[drop.key] = drop
            restored = restored + 1
        end
    end

    if restored > 0 then
        self.onListChanged()
        for i = 1, restored do self:Changed(self.active[i]) end
    end
    return restored
end

--- Empty the board, and optionally the history behind it.
function Board:Clear(includeHistory)
    for i = 1, #self.active do
        local drop = self.active[i]
        drop.generation = drop.generation + 1
    end
    self.active = {}
    self.byKey = {}
    if includeHistory then self.history = {} end
    self.onListChanged()
end

--- Remove every drop that matches `predicate` at once, without fades.
function Board:RemoveWhere(predicate)
    local removed = false
    for i = #self.active, 1, -1 do
        if predicate(self.active[i]) then
            local drop = table.remove(self.active, i)
            self.byKey[drop.key] = nil
            drop.generation = drop.generation + 1
            removed = true
        end
    end
    if removed then self.onListChanged() end
end

return Board
