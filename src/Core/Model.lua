local _, PRC = ...

--------------------------------------------------------------------------------
-- Model
--
-- One drop and everybody's answer to it. Nothing in this file touches the
-- client: every source (the retail loot history, the Classic chat lines, the
-- sample drops) turns what it reads into calls on this, and the display only
-- ever reads from it. That is what lets the part that decides who is shown as
-- the winner be tested without a client.
--
-- A drop holds one roller per name. A roller's state is one of the STATE
-- values below; "pending" means the player has a roll window and has not
-- answered it yet. Sources call SetRoller as often as they like - a field left
-- nil in an update keeps what was there, so a chat line that only carries a
-- roll number does not wipe the class learned from the roster.
--------------------------------------------------------------------------------

local Model = {}
PRC.Model = Model

local STATE = {
    NEED = "need",
    OFFSPEC = "offspec",
    TRANSMOG = "transmog",
    GREED = "greed",
    DISENCHANT = "disenchant",
    PASS = "pass",
    PENDING = "pending",
}
Model.STATE = STATE

-- Who beats whom. Main-spec Need beats off-spec Need beats Transmog beats
-- Greed; Disenchant is Greed's equal, the way the game has always treated it.
-- Pass and pending sit at the bottom, so a list in this order ends with the
-- people who took no part.
local RANK = {
    need = 1,
    offspec = 2,
    transmog = 3,
    greed = 4,
    disenchant = 4,
    pass = 6,
    pending = 7,
}
Model.RANK = RANK

-- The order the tally is written in, left to right, matching the bar.
Model.TALLY_ORDER = { "need", "offspec", "transmog", "greed", "disenchant", "pass", "pending" }

--------------------------------------------------------------------------------
-- Names and links
--------------------------------------------------------------------------------

local QUALITY_HEX = {
    [0] = "ff9d9d9d", [1] = "ffffffff", [2] = "ff1eff00", [3] = "ff0070dd",
    [4] = "ffa335ee", [5] = "ffff8000", [6] = "ffe6cc80", [7] = "ff00ccff", [8] = "ff00ccff",
}

--- The part of a name worth drawing: no realm. Two people with the same name
--- on different realms both keep their full name as the roller's key, so they
--- never merge - they just look alike on the bar, which is what the game's own
--- frames do too.
---@param name string|nil
---@return string|nil
function Model.ShortName(name)
    if type(name) ~= "string" then return nil end
    return (name:gsub("%-.*$", ""))
end

--- What identifies an item regardless of how the link was coloured or which
--- frame produced it. Chat lines and the roll window give the same item in
--- slightly different clothes; the item string inside is what they share.
---@param link string|nil
---@return string|nil
function Model.LinkKey(link)
    if type(link) ~= "string" then return nil end
    return link:match("|H(item:[^|]+)|h") or link
end

---@param link string|nil
---@return string name, string|nil colorHex "ffa335ee" when the link carries one
function Model.LinkParts(link)
    if type(link) ~= "string" then return "", nil end
    local color = link:match("|c(%x%x%x%x%x%x%x%x)")
    if not color then
        -- Newer clients colour an item link by quality number rather than hex.
        local quality = tonumber(link:match("|cnIQ(%d+):"))
        color = quality and QUALITY_HEX[quality] or nil
    end
    local name = link:match("|h%[(.-)%]|h") or link:match("%[(.-)%]") or link
    return name, color
end

--------------------------------------------------------------------------------
-- Timing
--------------------------------------------------------------------------------

--- The loot history reports a drop's start and duration without saying in what
--- unit, and the roll window reports milliseconds. Both are brought to seconds
--- on the GetTime() clock here, and anything implausible is thrown away rather
--- than shown as a countdown that is wrong.
---@param startTime number|nil
---@param duration number|nil
---@param now number GetTime()
---@return number startedAt, number|nil duration seconds
function Model.NormaliseTiming(startTime, duration, now)
    local d = tonumber(duration)
    if d and d > 1000 then d = d / 1000 end
    if not d or d <= 0 or d > 600 then d = nil end

    local s = tonumber(startTime)
    if s and now > 0 and s > now * 100 then s = s / 1000 end
    if not s or math.abs(now - s) > 600 or s > now + 1 then s = now end

    return s, d
end

--------------------------------------------------------------------------------
-- Drops
--------------------------------------------------------------------------------

---@param key string unique per drop
---@param link string|nil the item
---@param now number
---@param duration number|nil seconds
function Model.NewDrop(key, link, now, duration)
    local name, color = Model.LinkParts(link)
    return {
        key = key,
        link = link,
        linkKey = Model.LinkKey(link),
        itemName = name,
        itemColor = color,
        startedAt = now,
        duration = duration,
        rollers = {},
        byName = {},
        winner = nil,
        allPassed = false,
        tied = false,
        resolvedAt = nil,
        version = 0,
    }
end

local function Touch(drop)
    drop.version = drop.version + 1
    drop.ranked = nil
    drop.tally = nil
    drop.sheet = nil
end

--- Add or update one player's answer. Returns true when something visible
--- changed, so a source that replays an unchanged update costs no redraw.
---@param drop table
---@param name string full name as the source gave it
---@param fields table { class, state, roll, isSelf, isWinner }
---@return boolean changed
function Model.SetRoller(drop, name, fields)
    if type(name) ~= "string" or name == "" then return false end

    local roller = drop.byName[name]
    local changed = false

    if not roller then
        roller = {
            name = name,
            short = Model.ShortName(name),
            state = STATE.PENDING,
        }
        drop.byName[name] = roller
        drop.rollers[#drop.rollers + 1] = roller
        changed = true
    end

    for field, value in pairs(fields) do
        if value ~= nil and roller[field] ~= value then
            -- A choice is never taken back. Once somebody's answer is known, a
            -- later "pending" from a source that is behind cannot undo it.
            if not (field == "state" and value == STATE.PENDING and roller.state ~= STATE.PENDING) then
                roller[field] = value
                changed = true
            end
        end
    end

    if changed then Touch(drop) end
    return changed
end

--- Close a drop. A winner that is not yet on the roller list is added, because
--- "Name won" can be the only line a Classic client shows for somebody who
--- rolled while out of range.
---@param drop table
---@param winnerName string|nil
---@param allPassed boolean|nil
---@param now number
---@return boolean changed
function Model.Resolve(drop, winnerName, allPassed, now)
    if drop.resolvedAt then
        -- Late detail about a drop already called - a winner the source only
        -- just learned - is still taken, but the time it closed is not moved.
        if winnerName and drop.winner ~= winnerName then
            drop.winner = winnerName
            Model.SetRoller(drop, winnerName, { isWinner = true })
            Touch(drop)
            return true
        end
        return false
    end

    drop.resolvedAt = now
    drop.allPassed = allPassed and not winnerName or false

    if winnerName then
        drop.winner = winnerName
        Model.SetRoller(drop, winnerName, { isWinner = true })
    end

    Touch(drop)
    return true
end

function Model.IsResolved(drop)
    return drop.resolvedAt ~= nil
end

--------------------------------------------------------------------------------
-- Reading a drop
--------------------------------------------------------------------------------

local function Compare(a, b)
    -- The called winner always leads, whatever the numbers say: the server's
    -- word beats this file's arithmetic, and a tie broken by a re-roll would
    -- otherwise show the loser first.
    -- Compared as booleans: nil and false are both "not the winner", and a
    -- comparator that treats them as different calls two equal rollers unequal
    -- in both directions, which leaves the sort order undefined.
    local wa, wb = a.isWinner == true, b.isWinner == true
    if wa ~= wb then return wa end

    local ra, rb = RANK[a.state] or 8, RANK[b.state] or 8
    if ra ~= rb then return ra < rb end

    local na, nb = a.roll or -1, b.roll or -1
    if na ~= nb then return na > nb end

    return a.name < b.name
end

--- Everybody, best first: the order of the bar, the tooltip and the verdict.
--- Cached until the drop next changes.
---@param drop table
---@return table[]
function Model.Ranked(drop)
    if drop.ranked then return drop.ranked end

    local ranked = {}
    for i = 1, #drop.rollers do ranked[i] = drop.rollers[i] end
    table.sort(ranked, Compare)

    drop.ranked = ranked
    return ranked
end

--- How many chose what. Keys are STATE values; absent means none.
---@param drop table
---@return table<string, number> counts, number total
function Model.Tally(drop)
    if drop.tally then return drop.tally, #drop.rollers end

    local counts = {}
    for i = 1, #drop.rollers do
        local state = drop.rollers[i].state
        counts[state] = (counts[state] or 0) + 1
    end

    drop.tally = counts
    return counts, #drop.rollers
end

--- The roller who would win if the drop closed now, or nil while nobody has
--- chosen anything that can win.
---@param drop table
---@return table|nil
function Model.Leader(drop)
    local first = Model.Ranked(drop)[1]
    if not first then return nil end
    if first.state == STATE.PASS or first.state == STATE.PENDING then return nil end
    return first
end

--- The roller the game named as winner, if it has.
function Model.Winner(drop)
    return drop.winner and drop.byName[drop.winner] or nil
end

--------------------------------------------------------------------------------
-- The sheet: a drop laid out as the ledger draws it
--------------------------------------------------------------------------------

-- The choices that can win, and the order their columns stand in.
local CLAIMS = { "need", "offspec", "transmog", "greed", "disenchant" }
local IS_CLAIM = { need = true, offspec = true, transmog = true, greed = true, disenchant = true }
Model.IS_CLAIM = IS_CLAIM

-- Up to this many players, every one of them gets a row whatever they chose.
Model.PARTY_SIZE = 5

--- Players down the side, choices across the top.
---
--- A party lists everybody in the order they were seated, with a Pass column,
--- so the page fills in as the group answers. A raid would be twenty rows of
--- mostly passes, so there only the players who want the item get a row, best
--- claim first, and the rest are counted.
---
--- Need and Greed are always columns. Off-spec, Transmog and Disenchant appear
--- only once somebody has chosen them, so a client that never offers them
--- never shows an empty column for them.
---@param drop table
---@param cap integer the most rows a raid's sheet shows
---@return table sheet { raid, columns, columnOf, rows, more, passed, waiting, total }
function Model.Sheet(drop, cap)
    local sheet = drop.sheet
    if sheet and sheet.cap == cap then return sheet end

    local rollers = drop.rollers
    local raid = #rollers > Model.PARTY_SIZE

    local used = { need = true, greed = true }
    local passed, waiting = 0, 0
    for i = 1, #rollers do
        local state = rollers[i].state
        used[state] = true
        if state == STATE.PASS then
            passed = passed + 1
        elseif state == STATE.PENDING then
            waiting = waiting + 1
        end
    end

    local columns, columnOf = {}, {}
    for _, state in ipairs(CLAIMS) do
        if used[state] then
            columns[#columns + 1] = state
            columnOf[state] = #columns
        end
    end
    if not raid then
        columns[#columns + 1] = STATE.PASS
        columnOf[STATE.PASS] = #columns
    end

    local rows, more = {}, 0
    if raid then
        local ranked = Model.Ranked(drop)
        for i = 1, #ranked do
            if IS_CLAIM[ranked[i].state] then
                if #rows < cap then
                    rows[#rows + 1] = ranked[i]
                else
                    more = more + 1
                end
            end
        end
    else
        for i = 1, #rollers do rows[i] = rollers[i] end
    end

    sheet = {
        cap = cap, raid = raid,
        columns = columns, columnOf = columnOf,
        rows = rows, more = more,
        passed = passed, waiting = waiting, total = #rollers,
    }
    drop.sheet = sheet
    return sheet
end

--- How many have answered, out of how many were asked.
---@return number answered, number total
function Model.Progress(drop)
    local counts, total = Model.Tally(drop)
    return total - (counts.pending or 0), total
end

return Model
