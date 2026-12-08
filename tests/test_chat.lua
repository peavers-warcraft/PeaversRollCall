--------------------------------------------------------------------------------
-- The Classic chat reader: every roll line a client can print, read back into
-- who, what and how much.
--
-- The overlaps are the cases worth having. "%s passed on: %s" will happily read
-- "You passed on: [x]" as a player named "You", and the automatic-pass line as
-- a player named "Bob automatically". The parser must pick the specific line
-- every time, or a Classic raid sees ghosts on its leaves.
--------------------------------------------------------------------------------

local here = debug.getinfo(1, "S").source:sub(2)
local testsDir = here:match("^(.*)[/\\][^/\\]+$") or "."
local h = dofile(testsDir .. "/harness.lua")

local ChatParser = h.load("src/Core/ChatParser.lua")

-- The English client's strings, as the game ships them.
local STRINGS = {
    LOOT_ROLL_NEED = "%s has selected Need for: %s",
    LOOT_ROLL_GREED = "%s has selected Greed for: %s",
    LOOT_ROLL_DISENCHANT = "%s has selected Disenchant for: %s",
    LOOT_ROLL_PASSED = "%s passed on: %s",
    LOOT_ROLL_PASSED_AUTO = "%s automatically passed on: %s because he cannot loot that item.",
    LOOT_ROLL_PASSED_AUTO_FEMALE = "%s automatically passed on: %s because she cannot loot that item.",
    LOOT_ROLL_NEED_SELF = "You have selected Need for: %s",
    LOOT_ROLL_GREED_SELF = "You have selected Greed for: %s",
    LOOT_ROLL_PASSED_SELF = "You passed on: %s",
    LOOT_ROLL_PASSED_SELF_AUTO = "You automatically passed on: %s because you cannot loot that item.",
    LOOT_ROLL_ROLLED_NEED = "Need Roll - %d for %s by %s",
    LOOT_ROLL_ROLLED_GREED = "Greed Roll - %d for %s by %s",
    LOOT_ROLL_ROLLED_DE = "Disenchant Roll - %d for %s by %s",
    LOOT_ROLL_WON = "%s won: %s",
    LOOT_ROLL_YOU_WON = "You won: %s",
    LOOT_ROLL_ALL_PASSED = "Everyone passed on: %s",
    LOOT_ROLL_WON_NO_SPAM_NEED = "%1$s won: %3$s |cff818181(Need - %2$d)|r",
    LOOT_ROLL_YOU_WON_NO_SPAM_GREED = "You won: %2$s |cff818181(Greed - %1$d)|r",
}

local parser = ChatParser.New(STRINGS)
local ITEM = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"

local function check(line, expect, what)
    local r = parser:Parse(line)
    if not r then
        h.truthy(false, what .. " (no match)")
        return
    end
    for field, value in pairs(expect) do
        h.equal(r[field], value, what .. ": " .. field)
    end
end

--------------------------------------------------------------------------------
print("Compile")
--------------------------------------------------------------------------------

local pattern, args, literal = ChatParser.Compile("%1$s won: %3$s |cff818181(Need - %2$d)|r")
h.equal(table.concat(args, ","), "1,3,2", "positional captures keep their argument index")
h.equal(pattern, "^(.-) won: (.-) |cff818181%(Need %- (%d+)%)|r$", "pattern escapes magic characters")
h.truthy(literal > 0, "literal length counted")

--------------------------------------------------------------------------------
print("Choices")
--------------------------------------------------------------------------------

check("Brakka has selected Need for: " .. ITEM,
    { kind = "choice", state = "need", name = "Brakka", item = ITEM, isSelf = false }, "need")
check("Tov has selected Greed for: " .. ITEM, { state = "greed", name = "Tov" }, "greed")
check("Tov-Mograine has selected Disenchant for: " .. ITEM,
    { state = "disenchant", name = "Tov-Mograine" }, "disenchant, with a realm")
check("Rook passed on: " .. ITEM, { state = "pass", name = "Rook" }, "pass")
check("You have selected Need for: " .. ITEM, { state = "need", isSelf = true, item = ITEM }, "own need")
check("You passed on: " .. ITEM, { state = "pass", isSelf = true, name = nil }, "own pass is not a player called You")
check("Bob automatically passed on: " .. ITEM .. " because he cannot loot that item.",
    { state = "pass", name = "Bob", item = ITEM }, "auto pass is not a player called 'Bob automatically'")
check("Ann automatically passed on: " .. ITEM .. " because she cannot loot that item.",
    { state = "pass", name = "Ann" }, "auto pass, female form")
check("You automatically passed on: " .. ITEM .. " because you cannot loot that item.",
    { state = "pass", isSelf = true }, "own auto pass")

--------------------------------------------------------------------------------
print("Rolls")
--------------------------------------------------------------------------------

check("Need Roll - 87 for " .. ITEM .. " by Brakka",
    { kind = "roll", state = "need", roll = 87, name = "Brakka", item = ITEM }, "need roll")
check("Greed Roll - 1 for " .. ITEM .. " by Tov", { state = "greed", roll = 1, name = "Tov" }, "greed roll")
check("Disenchant Roll - 100 for " .. ITEM .. " by Tov", { state = "disenchant", roll = 100 }, "de roll")

--------------------------------------------------------------------------------
print("Results")
--------------------------------------------------------------------------------

check("Brakka won: " .. ITEM, { kind = "won", name = "Brakka", item = ITEM, isSelf = false }, "won")
check("You won: " .. ITEM, { kind = "won", isSelf = true, item = ITEM }, "own win is not a player called You")
check("Everyone passed on: " .. ITEM, { kind = "allpassed", item = ITEM }, "everyone passed")
check("Brakka won: " .. ITEM .. " |cff818181(Need - 87)|r",
    { kind = "won", state = "need", roll = 87, name = "Brakka", item = ITEM }, "won, quiet form")
check("You won: " .. ITEM .. " |cff818181(Greed - 12)|r",
    { kind = "won", state = "greed", roll = 12, isSelf = true, item = ITEM }, "own win, quiet form")

--------------------------------------------------------------------------------
print("Everything else")
--------------------------------------------------------------------------------

h.equal(parser:Parse("Brakka receives loot: " .. ITEM .. "."), nil, "plain loot is not a roll")
h.equal(parser:Parse(nil), nil, "nil line")
h.equal(ChatParser.New({}):Parse("Brakka won: " .. ITEM), nil, "a client without the strings reads nothing")

h.finish()
