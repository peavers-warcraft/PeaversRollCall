local _, PRC = ...

--------------------------------------------------------------------------------
-- Samples
--
-- Made-up drops, for the two times there is no real one to look at: the preview
-- shown while the board is being positioned, and /prc test, which plays rolls
-- out in real time so the whole lifecycle - answers being inked in, the leader
-- changing, the winner being sealed, the leaf folding - can be seen without a
-- group or a boss.
--
-- The test rolls are the ones in design/ledger-mockup.html, answer for answer
-- and to the same timings, so the game can be held up against the mockup.
--
-- The items are real item IDs, so the icons are the game's own, but nothing
-- here is sent anywhere or written down.
--------------------------------------------------------------------------------

local Model = PRC.Model

local Samples = {}
PRC.Samples = Samples

local ITEMS = {
    ring = { "ffa335ee", 17063, "Band of Accuria" },
    cloak = { "ff0070dd", 13340, "Cape of the Black Baron" },
    sword = { "ffa335ee", 17076, "Bonereaver's Edge" },
    shield = { "ff0070dd", 12602, "Draconian Deflector" },
}

local function Link(which)
    local item = ITEMS[which]
    return "|c" .. item[1] .. "|Hitem:" .. item[2] .. "::::::::60:::::|h[" .. item[3] .. "]|h|r"
end

-- "ME" is the player, wherever it appears below.
local ME = "ME"

local PARTY = {
    { "Brakka", "WARRIOR" }, { ME }, { "Tov", "PALADIN" }, { "Selwyn", "MAGE" }, { "Ilka", "ROGUE" },
}

-- name, class, choice, roll - in the order they answer.
local RAID = {
    { "Tov", "PALADIN", "greed", 41 }, { "Dusk", "PRIEST", "pass" }, { "Brakka", "WARRIOR", "need", 87 },
    { "Ilka", "ROGUE", "pass" }, { "Liri", "HUNTER", "transmog", 66 }, { "Selwyn", "MAGE", "pass" },
    { "Kesh", "DEATHKNIGHT", "need", 34 }, { "Vale", "EVOKER", "pass" }, { "Maren", "SHAMAN", "greed", 77 },
    { "Thessa", "WARLOCK", "pass" }, { "Orrin", "WARRIOR", "need", 71 }, { "Grum", "MONK", "pass" },
    { "Hask", "PALADIN", "offspec", 48 }, { ME, nil, "need", 62 }, { "Pell", "PRIEST", "pass" },
    { "Rowan", "HUNTER", "pass" }, { "Nyx", "DEMONHUNTER", "greed", 60 }, { "Sable", "ROGUE", "pass" },
    { "Wick", "DEATHKNIGHT", "need", 55 }, { "Ume", "MAGE", "pass" },
}

local function Me()
    local name = UnitName and UnitName("player") or "You"
    -- Not "UnitClass and UnitClass(...)": an `and` keeps only the first value,
    -- and the class token is the second.
    local class
    if UnitClass then
        class = select(2, UnitClass("player"))
    end
    return name, class
end

local function Seat(drop, members)
    local me, myClass = Me()
    for _, member in ipairs(members) do
        if member[1] == ME then
            Model.SetRoller(drop, me, { class = myClass, isSelf = true })
        else
            Model.SetRoller(drop, member[1], { class = member[2] })
        end
    end
end

--------------------------------------------------------------------------------
-- The preview: three drops frozen at telling moments
--------------------------------------------------------------------------------

function Samples.FillPreview(board, now)
    board:Clear(true)
    local me = Me()

    -- The board keeps its newest drop first and shows the oldest at the top,
    -- so these are added in the order they should read down the screen.

    -- A party roll, called, held open.
    local party = board:Add("sample:party", Link("ring"), now, nil)
    party.sample = true
    party.keepOpen = true
    Seat(party, PARTY)
    Model.SetRoller(party, "Brakka", { state = "need", roll = 87 })
    Model.SetRoller(party, me, { state = "need", roll = 62 })
    Model.SetRoller(party, "Tov", { state = "greed", roll = 41 })
    Model.SetRoller(party, "Selwyn", { state = "pass" })
    Model.SetRoller(party, "Ilka", { state = "pass" })
    Model.Resolve(party, "Brakka", false, now)

    -- A raid roll, still open.
    local raid = board:Add("sample:raid", Link("sword"), now, 120)
    raid.sample = true
    Seat(raid, RAID)
    for i = 1, 14 do
        local answer = RAID[i]
        Model.SetRoller(raid, answer[1] == ME and me or answer[1], { state = answer[3], roll = answer[4] })
    end

    -- One everybody passed on, folded as a called drop is.
    local passed = board:Add("sample:passed", Link("shield"), now, nil)
    passed.sample = true
    Seat(passed, PARTY)
    for _, roller in ipairs(passed.rollers) do Model.SetRoller(passed, roller.name, { state = "pass" }) end
    Model.Resolve(passed, nil, true, now)
end

--------------------------------------------------------------------------------
-- /prc test: the mockup's rolls, played on the real board
--------------------------------------------------------------------------------

-- Without Off-spec and Transmog, a roll that used them is the plain choice
-- they stand in for.
local PLAIN = { offspec = "need", transmog = "greed" }

-- at, who, choice, roll
local RING_SCRIPT = {
    { 0.90, "Tov", "greed", 41 },
    { 1.75, "Brakka", "need", 87 },
    { 2.55, "Ilka", "pass" },
    { 3.40, ME, "offspec", 62 },
    { 4.40, "Selwyn", "pass" },
}
local CLOAK_SCRIPT = {
    { 0.70, "Brakka", "pass" },
    { 1.50, "Selwyn", "transmog", 73 },
    { 2.40, ME, "greed", 91 },
    { 3.30, "Tov", "pass" },
    { 4.30, "Ilka", "greed", 18 },
}

local RAID_SCRIPT = {}
for i, answer in ipairs(RAID) do
    RAID_SCRIPT[i] = { 0.7 + (i - 1) * 0.34, answer[1], answer[3], answer[4] }
end

local testRun = 0

---@param options table { extra = true for Off-spec and Transmog, late = true to hold rolls back }
local function Play(board, key, link, members, script, duration, startDelay, options)
    C_Timer.After(startDelay, function()
        local drop = board:Add(key, link, GetTime(), duration)
        drop.sample = true
        Seat(drop, members)
        board:Changed(drop)

        local me = Me()
        local function Live() return board:Get(key) == drop and not drop.resolvedAt end
        local function Name(who) return who == ME and me or who end
        local function Choice(choice) return options.extra and choice or PLAIN[choice] or choice end

        for _, step in ipairs(script) do
            C_Timer.After(step[1], function()
                if not Live() then return end
                Model.SetRoller(drop, Name(step[2]), {
                    state = Choice(step[3]),
                    -- A Classic client says what was chosen as it happens and
                    -- what was rolled only once the window closes.
                    roll = not options.late and step[4] or nil,
                })
                board:Changed(drop)
            end)
        end

        C_Timer.After(script[#script][1] + 0.9, function()
            if not Live() then return end
            if options.late then
                for _, step in ipairs(script) do
                    if step[4] then Model.SetRoller(drop, Name(step[2]), { roll = step[4] }) end
                end
            end
            local leader = Model.Leader(drop)
            Model.Resolve(drop, leader and leader.name or nil, leader == nil, GetTime())
            board:Changed(drop)
        end)
    end)
end

--- Play the mockup's rolls.
---@param options table|nil { raid, extra, late }
function Samples.RunTest(board, options)
    options = options or {}
    testRun = testRun + 1
    local prefix = "test" .. testRun .. ":"

    if options.raid then
        Play(board, prefix .. "raid", Link("sword"), RAID, RAID_SCRIPT, 90, 0.3, options)
    else
        Play(board, prefix .. "ring", Link("ring"), PARTY, RING_SCRIPT, 60, 0.3, options)
        Play(board, prefix .. "cloak", Link("cloak"), PARTY, CLOAK_SCRIPT, 60, 1.7, options)
    end
end

return Samples
