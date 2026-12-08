local _, PRC = ...

--------------------------------------------------------------------------------
-- Motion
--
-- The ledger moves the way the mockup does: rows glide to a new place, a leaf
-- folds, a seal comes down with a little overshoot. The client's animation
-- groups cannot ease along a curve of our choosing, nor move an anchor or a
-- height, so those are driven from here: a list of running tweens, stepped by
-- one frame that is hidden - and so costs nothing - whenever the list is empty.
--
-- A tween belongs to an owner (a leaf, a row) and has a key. Starting another
-- with the same owner and key replaces it, which is what makes "glide to the
-- new slot" safe to call while the last glide is still running.
--------------------------------------------------------------------------------

local Motion = {}
PRC.Motion = Motion

--------------------------------------------------------------------------------
-- Easing
--------------------------------------------------------------------------------

--- The CSS cubic-bezier(x1, y1, x2, y2) timing function.
local function Bezier(x1, y1, x2, y2)
    local cx = 3 * x1
    local bx = 3 * (x2 - x1) - cx
    local ax = 1 - cx - bx
    local cy = 3 * y1
    local by = 3 * (y2 - y1) - cy
    local ay = 1 - cy - by

    return function(x)
        if x <= 0 then return 0 end
        if x >= 1 then return 1 end

        -- Newton's method for the curve parameter at this x. These curves are
        -- monotonic in x, so a handful of steps from t = x is plenty.
        local t = x
        for _ = 1, 8 do
            local error = ((ax * t + bx) * t + cx) * t - x
            if error > -0.0001 and error < 0.0001 then break end
            local slope = (3 * ax * t + 2 * bx) * t + cx
            if slope > -0.000001 and slope < 0.000001 then break end
            t = t - error / slope
        end
        if t < 0 then t = 0 elseif t > 1 then t = 1 end

        return ((ay * t + by) * t + cy) * t
    end
end

local function Linear(x)
    if x <= 0 then return 0 end
    if x >= 1 then return 1 end
    return x
end

Motion.Bezier = Bezier

-- The curves the mockup names, by what they are used for.
Motion.EASE = {
    linear = Linear,
    glide = Bezier(0.2, 0.8, 0.2, 1),     -- rows, the band, the fold
    enter = Bezier(0.16, 1, 0.3, 1),      -- a leaf sliding in
    ink = Bezier(0.2, 1.3, 0.4, 1),       -- a mark landing, a little past and back
    stamp = Bezier(0.2, 1.4, 0.4, 1),     -- the seal and the ring
    out = Bezier(0, 0, 0.58, 1),
    into = Bezier(0.42, 0, 1, 1),
}

--------------------------------------------------------------------------------
-- The running list
--------------------------------------------------------------------------------

local tweens = {}
local driver

local function Wake()
    if not driver and CreateFrame then
        driver = CreateFrame("Frame")
        driver:Hide()
        driver:SetScript("OnUpdate", function(_, elapsed) Motion.Step(elapsed) end)
    end
    if driver then driver:Show() end
end

--- Stop one tween without finishing it.
function Motion.Cancel(owner, key)
    for i = 1, #tweens do
        local tween = tweens[i]
        if tween.owner == owner and tween.key == key then tween.dead = true end
    end
end

--- Stop everything an owner has running, without finishing any of it.
function Motion.Stop(owner)
    for i = 1, #tweens do
        local tween = tweens[i]
        if tween.owner == owner then tween.dead = true end
    end
end

--- Run `fn(progress)` over `duration` seconds, eased, then `done()`. The last
--- call is always exactly fn(1). A curve that overshoots passes values above 1
--- on the way.
---@param owner table
---@param key string
---@param duration number seconds; 0 with a delay makes this a timer
---@param ease function|nil
---@param fn function|nil
---@param done function|nil
---@param delay number|nil seconds before it starts
function Motion.Run(owner, key, duration, ease, fn, done, delay)
    Motion.Cancel(owner, key)

    delay = delay or 0
    if duration <= 0 and delay <= 0 then
        if fn then fn(1) end
        if done then done() end
        return
    end

    tweens[#tweens + 1] = {
        owner = owner, key = key,
        t = -delay, duration = duration,
        ease = ease or Linear, fn = fn, done = done,
    }
    Wake()
end

--- Call `done` after `delay` seconds, unless the owner is stopped first.
function Motion.After(owner, key, delay, done)
    Motion.Run(owner, key, 0, nil, nil, done, delay)
end

--- Move a named value of the owner's from wherever it is to `target`. The
--- first time a value is set there is nowhere to move from, so it is placed.
---@param apply function called with each value on the way
function Motion.To(owner, key, target, duration, ease, apply)
    local values = owner.motion
    if not values then
        values = {}
        owner.motion = values
        owner.motionGoal = {}
    end

    local from = values[key]
    if from == nil or duration <= 0 or from == target then
        Motion.Cancel(owner, key)
        values[key] = target
        owner.motionGoal[key] = target
        apply(target)
        return
    end

    -- Already on its way there: leave it be rather than restart the curve.
    if owner.motionGoal[key] == target then return end
    owner.motionGoal[key] = target

    Motion.Run(owner, key, duration, ease, function(p)
        local value = from + (target - from) * p
        values[key] = value
        apply(value)
    end)
end

--- Forget every value Motion.To has placed for this owner, so the next call for
--- each places it again instead of moving to it.
function Motion.Reset(owner)
    Motion.Stop(owner)
    owner.motion = nil
    owner.motionGoal = nil
end

--- How many tweens are running. For the tests, and for nothing else.
function Motion.Count()
    local count = 0
    for i = 1, #tweens do
        if not tweens[i].dead then count = count + 1 end
    end
    return count
end

--- Advance everything by `elapsed` seconds. The driver frame calls this; the
--- tests call it directly.
function Motion.Step(elapsed)
    -- Tweens started from inside a callback are appended past `count` and get
    -- their first step next frame.
    local count = #tweens
    for i = 1, count do
        local tween = tweens[i]
        if not tween.dead then
            tween.t = tween.t + elapsed
            if tween.t >= 0 then
                if tween.duration <= 0 or tween.t >= tween.duration then
                    tween.dead = true
                    if tween.fn then tween.fn(1) end
                    if tween.done then tween.done() end
                elseif tween.fn then
                    tween.fn(tween.ease(tween.t / tween.duration))
                end
            end
        end
    end

    local kept = 0
    local total = #tweens
    for i = 1, total do
        local tween = tweens[i]
        if not tween.dead then
            kept = kept + 1
            tweens[kept] = tween
        end
    end
    for i = kept + 1, total do tweens[i] = nil end

    if kept == 0 and driver then driver:Hide() end
end

return Motion
