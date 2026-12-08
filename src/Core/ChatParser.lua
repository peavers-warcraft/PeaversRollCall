local _, PRC = ...

--------------------------------------------------------------------------------
-- ChatParser
--
-- Classic clients (Era, Anniversary, Mists) have no loot history API. What they
-- do have is the loot channel, which announces every choice, every roll and
-- every winner as a line built from a GlobalStrings format. Those formats are
-- turned back into patterns here, from whatever the client's own strings say,
-- so a German client is read in German without a translation table.
--
-- Two details decide whether this works at all:
--
--   * Some formats are positional ("%1$s won: %3$s (Need - %2$d)"), so a
--     capture's place in the line is not its place in the argument list. Each
--     pattern carries the argument index of every capture.
--
--   * Formats overlap. "%s passed on: %s" also matches "You passed on: [x]"
--     (as a player called "You") and the automatic-pass line (as a player
--     called "Bob automatically"). Trying the formats with the most literal
--     text first resolves every overlap the game ships, because the more
--     specific line is always the longer one.
--
-- Pure Lua: the strings come in as a table, so the tests hand it the English
-- formats and the client hands it _G.
--------------------------------------------------------------------------------

local ChatParser = {}
PRC.ChatParser = ChatParser

-- What each line means. `args` names the format's arguments in argument order;
-- `state` is the choice the line reports, if it reports one.
local SPECS = {
    { key = "LOOT_ROLL_NEED", kind = "choice", state = "need", args = { "name", "item" } },
    { key = "LOOT_ROLL_GREED", kind = "choice", state = "greed", args = { "name", "item" } },
    { key = "LOOT_ROLL_DISENCHANT", kind = "choice", state = "disenchant", args = { "name", "item" } },
    { key = "LOOT_ROLL_TRANSMOG", kind = "choice", state = "transmog", args = { "name", "item" } },
    { key = "LOOT_ROLL_PASSED", kind = "choice", state = "pass", args = { "name", "item" } },
    { key = "LOOT_ROLL_PASSED_AUTO", kind = "choice", state = "pass", args = { "name", "item" } },
    { key = "LOOT_ROLL_PASSED_AUTO_FEMALE", kind = "choice", state = "pass", args = { "name", "item" } },

    { key = "LOOT_ROLL_NEED_SELF", kind = "choice", state = "need", self = true, args = { "item" } },
    { key = "LOOT_ROLL_GREED_SELF", kind = "choice", state = "greed", self = true, args = { "item" } },
    { key = "LOOT_ROLL_DISENCHANT_SELF", kind = "choice", state = "disenchant", self = true, args = { "item" } },
    { key = "LOOT_ROLL_TRANSMOG_SELF", kind = "choice", state = "transmog", self = true, args = { "item" } },
    { key = "LOOT_ROLL_PASSED_SELF", kind = "choice", state = "pass", self = true, args = { "item" } },
    { key = "LOOT_ROLL_PASSED_SELF_AUTO", kind = "choice", state = "pass", self = true, args = { "item" } },

    { key = "LOOT_ROLL_ROLLED_NEED", kind = "roll", state = "need", args = { "roll", "item", "name" } },
    { key = "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", kind = "roll", state = "need", args = { "roll", "item", "name" } },
    { key = "LOOT_ROLL_ROLLED_GREED", kind = "roll", state = "greed", args = { "roll", "item", "name" } },
    { key = "LOOT_ROLL_ROLLED_DE", kind = "roll", state = "disenchant", args = { "roll", "item", "name" } },
    { key = "LOOT_ROLL_ROLLED_TRANSMOG", kind = "roll", state = "transmog", args = { "roll", "item", "name" } },

    { key = "LOOT_ROLL_WON", kind = "won", args = { "name", "item" } },
    { key = "LOOT_ROLL_YOU_WON", kind = "won", self = true, args = { "item" } },
    { key = "LOOT_ROLL_WON_NO_SPAM_NEED", kind = "won", state = "need", args = { "name", "roll", "item" } },
    { key = "LOOT_ROLL_WON_NO_SPAM_GREED", kind = "won", state = "greed", args = { "name", "roll", "item" } },
    { key = "LOOT_ROLL_WON_NO_SPAM_DE", kind = "won", state = "disenchant", args = { "name", "roll", "item" } },
    { key = "LOOT_ROLL_WON_NO_SPAM_TRANSMOG", kind = "won", state = "transmog", args = { "name", "roll", "item" } },
    { key = "LOOT_ROLL_YOU_WON_NO_SPAM_NEED", kind = "won", state = "need", self = true, args = { "roll", "item" } },
    { key = "LOOT_ROLL_YOU_WON_NO_SPAM_GREED", kind = "won", state = "greed", self = true, args = { "roll", "item" } },
    { key = "LOOT_ROLL_YOU_WON_NO_SPAM_DE", kind = "won", state = "disenchant", self = true, args = { "roll", "item" } },
    { key = "LOOT_ROLL_YOU_WON_NO_SPAM_TRANSMOG", kind = "won", state = "transmog", self = true, args = { "roll", "item" } },

    { key = "LOOT_ROLL_ALL_PASSED", kind = "allpassed", args = { "item" } },
}
ChatParser.SPECS = SPECS

--- A GlobalStrings format as an anchored Lua pattern, plus the argument index
--- each capture stands for. Plain "%s"/"%d" count up from one; positional
--- "%2$d" says its own index.
---@param fmt string
---@return string pattern, integer[] argIndex, integer literalLength
function ChatParser.Compile(fmt)
    local argIndex = {}
    local nextArg = 0
    local parts = {}
    local literal = 0
    local pos = 1
    local len = #fmt

    while pos <= len do
        local s, e, index, kind = fmt:find("%%(%d*)%$?([sd])", pos)
        if not s then
            local tail = fmt:sub(pos)
            parts[#parts + 1] = { text = tail }
            literal = literal + #tail
            break
        end

        if s > pos then
            local text = fmt:sub(pos, s - 1)
            parts[#parts + 1] = { text = text }
            literal = literal + #text
        end

        local n
        if index ~= "" then
            n = tonumber(index)
        else
            nextArg = nextArg + 1
            n = nextArg
        end
        argIndex[#argIndex + 1] = n
        parts[#parts + 1] = { kind = kind }

        pos = e + 1
    end

    -- Find the last capture, which may be greedy; every other string capture is
    -- lazy so it stops at the first piece of literal text that follows it.
    local lastCapture = 0
    for i = 1, #parts do
        if parts[i].kind then lastCapture = i end
    end

    local out = { "^" }
    for i = 1, #parts do
        local part = parts[i]
        if part.text then
            out[#out + 1] = (part.text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
        elseif part.kind == "d" then
            out[#out + 1] = "(%d+)"
        elseif i == lastCapture then
            out[#out + 1] = "(.+)"
        else
            out[#out + 1] = "(.-)"
        end
    end
    out[#out + 1] = "$"

    return table.concat(out), argIndex, literal
end

--- Build a parser from a table of format strings - _G in the game. Formats the
--- client does not have are skipped, which is how one list serves every
--- flavour.
---@param strings table
---@return table parser
function ChatParser.New(strings)
    local compiled = {}

    for _, spec in ipairs(SPECS) do
        local fmt = strings[spec.key]
        if type(fmt) == "string" and fmt ~= "" then
            local pattern, argIndex, literal = ChatParser.Compile(fmt)
            compiled[#compiled + 1] = {
                spec = spec,
                pattern = pattern,
                argIndex = argIndex,
                literal = literal,
            }
        end
    end

    table.sort(compiled, function(a, b)
        if a.literal ~= b.literal then return a.literal > b.literal end
        return a.spec.key < b.spec.key
    end)

    return setmetatable({ compiled = compiled }, { __index = ChatParser })
end

--- Read one loot-channel line. Returns nil for anything that is not about a
--- roll - most of that channel is "X receives loot".
---@param line string
---@return table|nil { kind, state, name, item, roll, isSelf, key }
function ChatParser:Parse(line)
    if type(line) ~= "string" then return nil end

    for i = 1, #self.compiled do
        local entry = self.compiled[i]
        local captures = { line:match(entry.pattern) }

        if captures[1] ~= nil then
            local spec = entry.spec
            local result = {
                kind = spec.kind,
                state = spec.state,
                isSelf = spec.self or false,
                key = spec.key,
            }

            for c = 1, #captures do
                local field = spec.args[entry.argIndex[c]]
                if field == "roll" then
                    result.roll = tonumber(captures[c])
                elseif field then
                    result[field] = captures[c]
                end
            end

            if result.item then return result end
        end
    end

    return nil
end

return ChatParser
