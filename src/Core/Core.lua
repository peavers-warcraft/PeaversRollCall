local _, PRC = ...

--------------------------------------------------------------------------------
-- Core
--
-- Joins the pieces: one Board for real drops, one for the preview, the Display
-- drawing whichever is in front, and the Source feeding the real one.
--
-- The preview takes over the display while the board is being positioned
-- (unlocked, or Edit Mode) so there is something to see while you place and
-- style it. Real drops keep arriving on the real board underneath, and are
-- there when the preview goes away.
--------------------------------------------------------------------------------

local Board = PRC.Board
local Display = PRC.Display
local Sources = PRC.Sources
local Samples = PRC.Samples

local Core = {}
PRC.Core = Core

Core.unlocked = false
Core.editing = false

local function Hooks(self, live)
    return {
        now = GetTime,
        after = live and C_Timer.After or function() end,
        linger = function() return PRC.Config.lingerSeconds or 5 end,
        isHeld = function(drop) return self.display:IsHeld(drop) end,
        onChanged = function(drop)
            if self.display.board and self.display.board.byKey[drop.key] == drop then
                self.display:Refresh(drop)
            end
        end,
        onListChanged = function()
            if self.display.board == (live and self.board or self.preview) then
                self.display:Relayout()
            end
        end,
        onExpire = function(drop)
            local board = live and self.board or self.preview
            self.display:Expire(drop, function() board:Remove(drop.key) end)
        end,
    }
end

function Core:Previewing()
    return self.unlocked or self.editing
end

function Core:ApplyBoard()
    if self:Previewing() then
        Samples.FillPreview(self.preview, GetTime())
        self.display:SetBoard(self.preview)
    else
        self.display:SetBoard(self.board)
    end
end

--- Single entry point for "config changed, make the world match".
function Core:ApplyConfig()
    self.display:Layout(PRC.Config, self.unlocked)
    self:ApplyBoard()
    self.display:Relayout(false)
end

function Core:SetUnlocked(unlocked)
    self.unlocked = unlocked and true or false
    self:ApplyConfig()
    return self.unlocked
end

function Core:ToggleUnlocked()
    return self:SetUnlocked(not self.unlocked)
end

function Core:SetEditing(editing)
    self.editing = editing and true or false
    self:ApplyBoard()
end

--- Play the sample rolls on the real board.
---@param options table|nil see Samples.RunTest
function Core:Test(options)
    if self:Previewing() then self:SetUnlocked(false) end
    Samples.RunTest(self.board, options)
end

--- Bring back the last few drops that have already faded.
function Core:Recall(count)
    return self.board:Recall(count or PRC.Config.maxCards or 5)
end

function Core:Clear()
    self.board:Clear(false)
end

function Core:Initialize()
    self.display = Display.New()
    self.board = Board.New(Hooks(self, true))
    self.preview = Board.New(Hooks(self, false))

    Sources.Start(self.board)
    self:ApplyConfig()
end

return Core
