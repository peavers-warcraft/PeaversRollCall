--------------------------------------------------------------------------------
-- The model: who is shown first, who is shown as the winner, and what an update
-- is allowed to change.
--
-- The order matters more than it looks. A raid's rows are listed in it, so the
-- top row is the player the heading says won - if the two ever disagree
-- the leaf contradicts itself, which is the exact confusion this addon exists
-- to remove.
--------------------------------------------------------------------------------

local here = debug.getinfo(1, "S").source:sub(2)
local testsDir = here:match("^(.*)[/\\][^/\\]+$") or "."
local h = dofile(testsDir .. "/harness.lua")

local Model = h.load("src/Core/Model.lua")

local LINK = "|cffa335ee|Hitem:12345::::::::80:::::|h[Ring of the Hollow Tide]|h|r"

--------------------------------------------------------------------------------
print("Links and names")
--------------------------------------------------------------------------------

local name, color = Model.LinkParts(LINK)
h.equal(name, "Ring of the Hollow Tide", "item name from a link")
h.equal(color, "ffa335ee", "quality colour from a link")
h.equal(Model.LinkKey(LINK), "item:12345::::::::80:::::", "link key is the item string")
h.equal(Model.LinkKey("|cff0070dd|Hitem:12345::::::::80:::::|h[Ring of the Hollow Tide]|h|r"),
    Model.LinkKey(LINK), "the same item in another colour has the same key")
h.equal(Model.ShortName("Brakka-Draenor"), "Brakka", "realm dropped")
h.equal(Model.ShortName("Brakka"), "Brakka", "no realm left alone")
h.equal(Model.ShortName(nil), nil, "nil name")

--------------------------------------------------------------------------------
print("Ranking")
--------------------------------------------------------------------------------

local drop = Model.NewDrop("d1", LINK, 100, 60)
Model.SetRoller(drop, "Rook", { class = "HUNTER", state = "pass" })
Model.SetRoller(drop, "Tov", { class = "PALADIN", state = "greed", roll = 96 })
Model.SetRoller(drop, "Ilyse", { class = "MAGE", state = "need", roll = 41 })
Model.SetRoller(drop, "Brakka", { class = "WARRIOR", state = "need", roll = 87 })
Model.SetRoller(drop, "Vexi", { class = "ROGUE", state = "transmog", roll = 99 })
Model.SetRoller(drop, "Moss", { class = "DRUID" })
Model.SetRoller(drop, "Ondra", { class = "PRIEST", state = "offspec", roll = 100 })

local ranked = Model.Ranked(drop)
local order = {}
for i = 1, #ranked do order[i] = ranked[i].name end
h.equal(table.concat(order, ","), "Brakka,Ilyse,Ondra,Vexi,Tov,Rook,Moss",
    "need beats off-spec beats transmog beats greed; pass then pending last")

h.equal(Model.Leader(drop).name, "Brakka", "the leader is the best need")
local answered, total = Model.Progress(drop)
h.equal(answered, 6, "six have answered")
h.equal(total, 7, "seven were asked")

local counts = Model.Tally(drop)
h.equal(counts.need, 2, "two need")
h.equal(counts.pending, 1, "one pending")
h.equal(counts.greed, 1, "one greed")

--------------------------------------------------------------------------------
print("The called winner leads, whatever the numbers")
--------------------------------------------------------------------------------

-- A tie broken by a re-roll the client never shows: the game names Ilyse, and
-- the leaf has to agree with the game rather than with its own arithmetic.
h.truthy(Model.Resolve(drop, "Ilyse", false, 130), "resolving changes the drop")
h.equal(Model.Ranked(drop)[1].name, "Ilyse", "the winner is first on the bar")
h.equal(Model.Winner(drop).name, "Ilyse", "Winner reads the called winner")
h.equal(drop.allPassed, false, "a drop with a winner was not all passed")
h.equal(drop.resolvedAt, 130, "resolved time recorded")
h.equal(Model.Resolve(drop, "Ilyse", false, 140), false, "resolving again changes nothing")
h.equal(drop.resolvedAt, 130, "and does not move the time it closed")

--------------------------------------------------------------------------------
print("Updates")
--------------------------------------------------------------------------------

local d2 = Model.NewDrop("d2", LINK, 0)
h.truthy(Model.SetRoller(d2, "Brakka", { class = "WARRIOR" }), "a new roller is a change")
h.equal(d2.byName.Brakka.state, "pending", "a new roller starts pending")
h.equal(Model.SetRoller(d2, "Brakka", { class = "WARRIOR" }), false, "an identical update is not a change")
local v = d2.version
Model.SetRoller(d2, "Brakka", { state = "need" })
h.truthy(d2.version > v, "a real change bumps the version")
Model.SetRoller(d2, "Brakka", { roll = 55, class = nil })
h.equal(d2.byName.Brakka.class, "WARRIOR", "a nil field keeps what was known")
h.equal(d2.byName.Brakka.roll, 55, "the roll is taken")
h.equal(Model.SetRoller(d2, "Brakka", { state = "pending" }), false, "a stale pending cannot undo a choice")
h.equal(d2.byName.Brakka.state, "need", "the choice stands")
h.equal(Model.SetRoller(d2, "", { state = "need" }), false, "an empty name is ignored")

--------------------------------------------------------------------------------
print("Everyone passed")
--------------------------------------------------------------------------------

local d3 = Model.NewDrop("d3", LINK, 0)
Model.SetRoller(d3, "A", { state = "pass" })
Model.SetRoller(d3, "B", { state = "pass" })
h.equal(Model.Leader(d3), nil, "nobody leads when everybody passed")
Model.Resolve(d3, nil, true, 5)
h.equal(d3.allPassed, true, "all passed")
h.equal(Model.Winner(d3), nil, "no winner")

-- A winner the roster never mentioned - out of range on a Classic client.
local d4 = Model.NewDrop("d4", LINK, 0)
Model.Resolve(d4, "Stranger", false, 5)
h.equal(#d4.rollers, 1, "the unseen winner is added")
h.equal(Model.Ranked(d4)[1].isWinner, true, "and marked as the winner")

-- A winner learned after the drop closed is still taken.
local d5 = Model.NewDrop("d5", LINK, 0)
Model.SetRoller(d5, "A", { state = "need", roll = 10 })
Model.Resolve(d5, nil, false, 5)
h.truthy(Model.Resolve(d5, "A", false, 9), "a late winner is a change")
h.equal(d5.resolvedAt, 5, "the close time stays where it was")
h.equal(Model.Winner(d5).name, "A", "late winner recorded")

--------------------------------------------------------------------------------
print("Timing")
--------------------------------------------------------------------------------

local s, d = Model.NormaliseTiming(1000, 60, 1010)
h.equal(s, 1000, "seconds start kept")
h.equal(d, 60, "seconds duration kept")

s, d = Model.NormaliseTiming(1000000, 60000, 1010)
h.equal(s, 1000, "milliseconds start brought to seconds")
h.equal(d, 60, "milliseconds duration brought to seconds")

s, d = Model.NormaliseTiming(5, 0, 5000)
h.equal(s, 5000, "an implausible start falls back to now")
h.equal(d, nil, "a zero duration is no duration")

s, d = Model.NormaliseTiming(nil, 999999, 50)
h.equal(s, 50, "no start means now")
h.equal(d, nil, "a duration over ten minutes is thrown away")

--------------------------------------------------------------------------------
print("Newer item links")
--------------------------------------------------------------------------------

local newName, newColor = Model.LinkParts("|cnIQ4:|Hitem:19019::::::::80:::::|h[Thunderfury]|h|r")
h.equal(newName, "Thunderfury", "the name is read from a quality-numbered link")
h.equal(newColor, "ffa335ee", "and quality 4 is epic purple")

--------------------------------------------------------------------------------
print("The sheet: a party")
--------------------------------------------------------------------------------

local party = Model.NewDrop("p", nil, 0, 60)
for _, name in ipairs({ "Brakka", "Peavers", "Tov", "Selwyn", "Ilka" }) do
    Model.SetRoller(party, name, {})
end
local sheet = Model.Sheet(party, 10)
h.equal(sheet.raid, false, "five players are a party")
h.equal(table.concat(sheet.columns, ","), "need,greed,pass", "Need, Greed and Pass, before anybody answers")
h.equal(#sheet.rows, 5, "everybody has a row")
h.equal(sheet.rows[2].name, "Peavers", "in the order they were seated")
h.equal(sheet.waiting, 5, "all still to answer")
h.equal(Model.Sheet(party, 10), sheet, "the sheet is kept until the drop changes")

Model.SetRoller(party, "Tov", { state = "greed", roll = 41 })
Model.SetRoller(party, "Brakka", { state = "need", roll = 87 })
Model.SetRoller(party, "Ilka", { state = "pass" })
sheet = Model.Sheet(party, 10)
h.equal(sheet.rows[1].name, "Brakka", "answers do not reorder a party's rows")
h.equal(sheet.rows[3].name, "Tov", "wherever they rank")
h.equal(sheet.columnOf.need, 1, "Need is the first column")
h.equal(sheet.columnOf.pass, 3, "Pass the last")
h.equal(sheet.passed, 1, "one pass counted")
h.equal(sheet.waiting, 2, "two still to answer")

Model.SetRoller(party, "Selwyn", { state = "transmog", roll = 73 })
sheet = Model.Sheet(party, 10)
h.equal(table.concat(sheet.columns, ","), "need,transmog,greed,pass", "a Transmog roll adds its column, in rank order")
h.equal(sheet.columnOf.greed, 3, "and moves Greed along")

--------------------------------------------------------------------------------
print("The sheet: a raid")
--------------------------------------------------------------------------------

local raid = Model.NewDrop("r", nil, 0, 60)
for i = 1, 20 do Model.SetRoller(raid, "Player" .. string.format("%02d", i), {}) end
sheet = Model.Sheet(raid, 4)
h.equal(sheet.raid, true, "twenty players are a raid")
h.equal(table.concat(sheet.columns, ","), "need,greed", "which has no Pass column")
h.equal(#sheet.rows, 0, "and no rows until somebody wants the item")

Model.SetRoller(raid, "Player03", { state = "greed", roll = 90 })
Model.SetRoller(raid, "Player07", { state = "need", roll = 12 })
Model.SetRoller(raid, "Player09", { state = "pass" })
Model.SetRoller(raid, "Player11", { state = "need", roll = 55 })
sheet = Model.Sheet(raid, 4)
h.equal(#sheet.rows, 3, "a row for each player who wants it")
h.equal(sheet.rows[1].name, "Player11", "best claim first: the higher Need")
h.equal(sheet.rows[2].name, "Player07", "then the lower")
h.equal(sheet.rows[3].name, "Player03", "then Greed, whatever it rolled")
h.equal(sheet.passed, 1, "the pass is counted, not listed")
h.equal(sheet.waiting, 16, "with the rest yet to answer")

Model.SetRoller(raid, "Player12", { state = "greed", roll = 5 })
Model.SetRoller(raid, "Player13", { state = "greed", roll = 6 })
sheet = Model.Sheet(raid, 4)
h.equal(#sheet.rows, 4, "no more rows than the cap")
h.equal(sheet.more, 1, "and the overflow counted")
h.equal(sheet.rows[4].name, "Player13", "the lowest roll is the one left off")

h.finish()
