local S = dofile('src/viewmodels/state.lua')
local H = dofile('src/viewmodels/host.lua')
local GUARD = dofile('src/guard.lua')

local Marquee = {}

local tick, generation = nil, 0

local schedule = function(gen)
  S.ctx:after(400, function()
    GUARD.safe(tick, gen)
  end)
end

tick = function(gen)
  if not S.ticker or S.ticker.gen ~= gen then
    return
  end
  S.ticker.steps = S.ticker.steps + 1
  S.ticker.offset = S.ticker.offset + 2
  if S.ticker.steps >= 60 then
    S.ticker = nil
  else
    H.invalidate()
    schedule(gen)
  end
end

Marquee.start = function(e)
  generation = generation + 1
  local gen = generation
  S.ticker = { key = e.id or e.title, offset = 0, steps = 0, gen = gen }
  H.invalidate()
  schedule(gen)
end

Marquee.stop = function()
  generation = generation + 1
  S.ticker = nil
end

return Marquee
